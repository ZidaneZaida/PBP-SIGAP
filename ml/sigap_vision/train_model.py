"""Skrip training, evaluasi, kalibrasi, & ekspor TFLite (float16 + int8) SIGAP-Vision.

Skema 4 kelas berbasis pola visual yang terlihat:
  0: minor           (bangunan/dinding utuh atau retak rambut non-struktural)
  1: shear_crack     (retak geser diagonal / X pada dinding atau kolom/balok)
  2: rebar_spalling  (beton terkelupas dengan tulangan besi terlihat)
  3: not_building    (objek bukan bangunan)

Juga mendukung direktori split dengan skema fallback 3 kelas (`minor`, `damaged`,
`not_building`) apabila pengguna menyetujui fallback secara eksplisit.
"""

from __future__ import annotations

import argparse
import csv
import gc
import json
import math
import os
import time
from collections import Counter, defaultdict
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

import numpy as np
import tensorflow as tf
from PIL import Image, ImageOps
from sklearn.metrics import classification_report, confusion_matrix

DEFAULT_CLASSES: tuple[str, ...] = (
    "minor",
    "shear_crack",
    "rebar_spalling",
    "not_building",
)
ALLOWED_IMAGE_SIZES: tuple[int, ...] = (224, 256, 320)
ALLOWED_BACKBONES: tuple[str, ...] = ("small", "large")
DEFAULT_BACKBONE = "large"
BACKBONE_NAMES: dict[str, str] = {
    "small": "MobileNetV3Small",
    "large": "MobileNetV3Large",
}
MODEL_VERSION = "1.1.0"
ARCHITECTURE = BACKBONE_NAMES[DEFAULT_BACKBONE]
NORMALIZATION_MODE = "minus1_1"
MAX_TFLITE_BYTES = 8 * 1024 * 1024  # Target batas NFR-AI-02: < 8 MB
IMAGE_EXTS: frozenset[str] = frozenset({".jpg", ".jpeg", ".png", ".webp", ".bmp"})

CLASS_RECALL_BOOST: dict[str, float] = {
    "rebar_spalling": 1.08,
    "shear_crack": 1.0,
    "damaged": 1.05,
}

PRODUCT_LIMITATIONS_TEXT = (
    'Hasil "minor" berarti "tidak terlihat tanda serius di foto ini", '
    "bukan jaminan aman. Aplikasi bukan pengganti penilaian insinyur struktur."
)


def resolve_class_names(train_dir: Path) -> tuple[str, ...]:
    """Menentukan urutan kelas tetap sesuai subfolder aktual di `--train-dir`."""
    present = {p.name for p in train_dir.iterdir() if p.is_dir()}
    if set(DEFAULT_CLASSES).issubset(present):
        return DEFAULT_CLASSES
    fallback_3 = ("minor", "damaged", "not_building")
    if set(fallback_3).issubset(present):
        return fallback_3
    raise ValueError(
        f"Struktur kelas di {train_dir} tidak dikenali ({sorted(present)}). "
        f"Harus memuat {DEFAULT_CLASSES} atau {fallback_3}."
    )


def count_split_images(split_dir: Path | None, class_names: tuple[str, ...]) -> dict[str, int]:
    """Menghitung jumlah berkas gambar valid per kelas pada satu folder split."""
    if split_dir is None or not split_dir.exists():
        return {}
    counts: dict[str, int] = {}
    for cls_name in class_names:
        cls_dir = split_dir / cls_name
        if not cls_dir.is_dir():
            counts[cls_name] = 0
            continue
        counts[cls_name] = sum(
            1
            for p in cls_dir.rglob("*")
            if p.is_file() and p.suffix.lower() in IMAGE_EXTS
        )
    return counts


def load_directory_dataset(
    split_dir: Path,
    class_names: tuple[str, ...],
    *,
    image_size: int,
    batch_size: int,
    shuffle: bool,
    seed: int = 42,
    augment_multiplier: int = 1,
) -> tf.data.Dataset:
    """Memuat `tf.data.Dataset` dengan center-crop 1:1 dan prefetch hemat RAM."""
    ds = tf.keras.utils.image_dataset_from_directory(
        split_dir,
        labels="inferred",
        label_mode="categorical",
        class_names=list(class_names),
        shuffle=shuffle,
        seed=seed,
        image_size=(image_size, image_size),
        batch_size=batch_size,
        interpolation="bilinear",
        crop_to_aspect_ratio=True,
    )
    if shuffle and augment_multiplier > 1:
        ds = ds.repeat(augment_multiplier)
    return ds.prefetch(2)


def validate_non_empty_splits(
    train_counts: dict[str, int],
    val_counts: dict[str, int],
    class_names: tuple[str, ...],
) -> None:
    """Memastikan setiap kelas pada train dan val memiliki minimal 1 sampel."""
    empty_train = [c for c in class_names if train_counts.get(c, 0) <= 0]
    empty_val = [c for c in class_names if val_counts.get(c, 0) <= 0]
    if empty_train:
        raise ValueError(
            f"Folder train memiliki kelas kosong tanpa gambar: {empty_train}. "
            "Periksa hasil kurasi dataset di Langkah 3."
        )
    if empty_val:
        raise ValueError(
            f"Folder val memiliki kelas kosong tanpa gambar: {empty_val}. "
            "Periksa split validasi di Langkah 3."
        )


def compute_balanced_class_weights(
    train_source: dict[str, int] | tf.data.Dataset,
    class_names: tuple[str, ...],
) -> dict[int, float]:
    """Menghitung bobot kelas seimbang dari hitungan direktori tanpa memuat gambar ke RAM."""
    if isinstance(train_source, dict):
        counts = {
            idx: int(train_source.get(cls_name, 0))
            for idx, cls_name in enumerate(class_names)
            if int(train_source.get(cls_name, 0)) > 0
        }
    else:
        counts = {}
        for _, labels in train_source.unbatch():
            arr = labels.numpy()
            idx = int(np.argmax(arr)) if np.ndim(arr) > 0 else int(arr)
            counts[idx] = counts.get(idx, 0) + 1

    total = sum(counts.values())
    n_classes = len(counts)
    weight_map = {
        idx: float(total / (n_classes * count))
        for idx, count in counts.items()
    }

    for idx, cls_name in enumerate(class_names):
        if idx in weight_map and cls_name in CLASS_RECALL_BOOST:
            weight_map[idx] *= CLASS_RECALL_BOOST[cls_name]
    return weight_map


def build_model(
    *,
    image_size: int,
    num_classes: int,
    backbone_variant: str = DEFAULT_BACKBONE,
) -> tuple[tf.keras.Model, tf.keras.Model]:
    """Membangun model MobileNetV3 (small/large) dengan augmentasi & regularisasi L2."""
    if backbone_variant not in ALLOWED_BACKBONES:
        raise ValueError(
            f"backbone_variant harus salah satu dari {ALLOWED_BACKBONES}, bukan {backbone_variant}."
        )

    augmentation = tf.keras.Sequential(
        [
            tf.keras.layers.RandomFlip("horizontal"),
            tf.keras.layers.RandomRotation(0.10),
            tf.keras.layers.RandomZoom((-0.18, 0.15)),
            tf.keras.layers.RandomTranslation(0.08, 0.08),
            tf.keras.layers.RandomContrast(0.22),
            tf.keras.layers.RandomBrightness(0.22),
        ],
        name="data_augmentation",
    )

    backbone_cls = (
        tf.keras.applications.MobileNetV3Large
        if backbone_variant == "large"
        else tf.keras.applications.MobileNetV3Small
    )
    backbone = backbone_cls(
        input_shape=(image_size, image_size, 3),
        include_top=False,
        weights="imagenet",
        include_preprocessing=False,
    )
    backbone.trainable = False

    inputs = tf.keras.Input(shape=(image_size, image_size, 3), name="image_input")
    x = augmentation(inputs)
    x = tf.keras.layers.Rescaling(scale=1.0 / 127.5, offset=-1.0, name="norm_minus1_1")(x)
    x = tf.keras.layers.GaussianNoise(0.025, name="sensor_noise")(x)
    x = backbone(x, training=False)
    x = tf.keras.layers.GlobalAveragePooling2D(name="gap")(x)
    x = tf.keras.layers.Dropout(0.35, name="head_dropout")(x)
    x = tf.keras.layers.Dense(
        128,
        activation="swish",
        kernel_regularizer=tf.keras.regularizers.l2(1e-4),
        name="head_dense",
    )(x)
    x = tf.keras.layers.Dropout(0.25, name="head_dropout_2")(x)
    outputs = tf.keras.layers.Dense(
        num_classes,
        activation="softmax",
        name="predictions",
    )(x)

    model = tf.keras.Model(inputs=inputs, outputs=outputs, name="sigap_vision_v1")
    return model, backbone


def build_inference_model(
    trained_model: tf.keras.Model,
    backbone: tf.keras.Model,
    *,
    image_size: int,
) -> tf.keras.Model:
    """Membangun model ekspor tanpa augmentasi/noise agar input float32 [-1, 1] siap pakai."""
    inputs = tf.keras.Input(shape=(image_size, image_size, 3), name="image_input")
    gap = trained_model.get_layer("gap")
    dropout = trained_model.get_layer("head_dropout")
    dense = trained_model.get_layer("head_dense")
    dropout_2 = trained_model.get_layer("head_dropout_2")
    head = trained_model.get_layer("predictions")

    x = backbone(inputs, training=False)
    x = gap(x)
    x = dropout(x, training=False)
    x = dense(x)
    x = dropout_2(x, training=False)
    outputs = head(x)
    return tf.keras.Model(inputs=inputs, outputs=outputs, name="sigap_vision_infer")


def train_two_stage(
    model: tf.keras.Model,
    backbone: tf.keras.Model,
    train_ds: tf.data.Dataset,
    val_ds: tf.data.Dataset,
    class_weights: dict[int, float],
    *,
    stage1_epochs: int = 10,
    stage2_epochs: int = 18,
    unfreeze_top_layers: int = 60,
) -> None:
    """Melatih model dalam 2 tahap dengan label smoothing & AdamW."""
    loss_fn = tf.keras.losses.CategoricalCrossentropy(label_smoothing=0.05)

    callbacks_stage1 = [
        tf.keras.callbacks.EarlyStopping(
            monitor="val_loss",
            patience=3,
            restore_best_weights=True,
        ),
        tf.keras.callbacks.ReduceLROnPlateau(
            monitor="val_loss",
            factor=0.5,
            patience=2,
            min_lr=1e-6,
        ),
    ]

    model.compile(
        optimizer=tf.keras.optimizers.AdamW(learning_rate=1e-3, weight_decay=1e-4),
        loss=loss_fn,
        metrics=["accuracy"],
    )
    print("\n=== Tahap 1: Training head (backbone dibekukan) ===")
    model.fit(
        train_ds,
        validation_data=val_ds,
        epochs=stage1_epochs,
        class_weight=class_weights,
        callbacks=callbacks_stage1,
    )

    backbone.trainable = True
    freeze_until = max(0, len(backbone.layers) - unfreeze_top_layers)
    for layer in backbone.layers[:freeze_until]:
        layer.trainable = False
    for layer in backbone.layers[freeze_until:]:
        if isinstance(layer, tf.keras.layers.BatchNormalization):
            layer.trainable = False

    callbacks_stage2 = [
        tf.keras.callbacks.EarlyStopping(
            monitor="val_loss",
            patience=5,
            restore_best_weights=True,
        ),
        tf.keras.callbacks.ReduceLROnPlateau(
            monitor="val_loss",
            factor=0.5,
            patience=2,
            min_lr=1e-6,
        ),
    ]

    model.compile(
        optimizer=tf.keras.optimizers.AdamW(learning_rate=5e-5, weight_decay=1e-4),
        loss=loss_fn,
        metrics=["accuracy"],
    )
    print("\n=== Tahap 2: Fine-tuning lapisan akhir backbone ===")
    model.fit(
        train_ds,
        validation_data=val_ds,
        epochs=stage2_epochs,
        class_weight=class_weights,
        callbacks=callbacks_stage2,
    )


def _list_split_image_paths(
    split_dir: Path,
    class_names: tuple[str, ...],
) -> tuple[list[Path], list[int]]:
    """Mengumpulkan seluruh pasangan `(path, label_idx)` secara deterministik."""
    paths: list[Path] = []
    labels: list[int] = []
    for idx, cls_name in enumerate(class_names):
        cls_dir = split_dir / cls_name
        if not cls_dir.is_dir():
            continue
        cls_files = sorted(
            p
            for p in cls_dir.rglob("*")
            if p.is_file() and p.suffix.lower() in IMAGE_EXTS
        )
        for p in cls_files:
            paths.append(p)
            labels.append(idx)
    return paths, labels


def _preprocess_pil_for_model(path: Path, image_size: int) -> np.ndarray:
    """Memuat gambar sesuai alur resize Flutter/model (`[H, W, 3]` float32 `[-1, 1]`)."""
    with Image.open(path) as img:
        oriented = ImageOps.exif_transpose(img).convert("RGB")
        w, h = oriented.size
        side = min(w, h)
        left = (w - side) // 2
        top = (h - side) // 2
        cropped = (
            oriented
            if w == h
            else oriented.crop((left, top, left + side, top + side))
        )
        resized = cropped.resize((image_size, image_size), Image.Resampling.BILINEAR)
        arr = np.asarray(resized, dtype=np.float32)
    return (arr / 127.5) - 1.0


def evaluate_split(
    infer_model: tf.keras.Model,
    split_dir: Path,
    class_names: tuple[str, ...],
    *,
    split_label: str,
    image_size: int,
    batch_size: int = 32,
) -> dict[str, Any]:
    """Mengevaluasi model pada split tertentu beserta daftar seluruh salah prediksi."""
    paths, y_true = _list_split_image_paths(split_dir, class_names)
    if not paths:
        return {"empty": True, "split": split_label, "total": 0}

    probs_list: list[np.ndarray] = []
    for start in range(0, len(paths), batch_size):
        batch_paths = paths[start : start + batch_size]
        batch_arr = np.stack(
            [_preprocess_pil_for_model(p, image_size) for p in batch_paths],
            axis=0,
        )
        probs_list.append(infer_model(batch_arr, training=False).numpy())

    probs_arr = np.concatenate(probs_list, axis=0)
    y_pred = np.argmax(probs_arr, axis=1).tolist()

    report_str = classification_report(
        y_true,
        y_pred,
        labels=list(range(len(class_names))),
        target_names=list(class_names),
        digits=4,
        zero_division=0,
    )
    report_dict = classification_report(
        y_true,
        y_pred,
        labels=list(range(len(class_names))),
        target_names=list(class_names),
        output_dict=True,
        zero_division=0,
    )
    cm = confusion_matrix(
        y_true,
        y_pred,
        labels=list(range(len(class_names))),
    )

    minor_idx = class_names.index("minor") if "minor" in class_names else -1
    serious_false_negatives: dict[str, int] = {}
    for dmg_cls in ("rebar_spalling", "shear_crack", "damaged"):
        if dmg_cls in class_names and minor_idx >= 0:
            dmg_idx = class_names.index(dmg_cls)
            serious_false_negatives[f"{dmg_cls}_predicted_as_minor"] = int(
                cm[dmg_idx, minor_idx]
            )

    misclassified: list[dict[str, Any]] = []
    for idx, (p, yt, yp) in enumerate(zip(paths, y_true, y_pred)):
        if yt != yp:
            conf = float(probs_arr[idx, yp])
            misclassified.append(
                {
                    "filepath": str(p),
                    "true_label": class_names[yt],
                    "pred_label": class_names[yp],
                    "confidence": round(conf, 4),
                    "probs": {
                        cls_name: round(float(probs_arr[idx, c_i]), 4)
                        for c_i, cls_name in enumerate(class_names)
                    },
                }
            )
    misclassified.sort(key=lambda item: item["confidence"], reverse=True)

    print(f"\n=== Evaluasi Split: {split_label} ({len(paths)} gambar) ===")
    print(report_str)
    print("Confusion Matrix (baris=asli, kolom=prediksi):")
    print(cm)
    for dmg_cls in ("rebar_spalling", "shear_crack"):
        if dmg_cls in class_names:
            rec = float(report_dict.get(dmg_cls, {}).get("recall", 0.0))
            print(f"RECALL {dmg_cls}: {rec:.4f}")
    if serious_false_negatives:
        print("Kesalahan berbahaya (kerusakan dianggap minor):", serious_false_negatives)

    return {
        "empty": False,
        "split": split_label,
        "total": len(paths),
        "accuracy": float(report_dict.get("accuracy", 0.0)),
        "macro_f1": float(report_dict.get("macro avg", {}).get("f1-score", 0.0)),
        "per_class": {
            cls_name: {
                "precision": float(report_dict.get(cls_name, {}).get("precision", 0.0)),
                "recall": float(report_dict.get(cls_name, {}).get("recall", 0.0)),
                "f1": float(report_dict.get(cls_name, {}).get("f1-score", 0.0)),
                "support": int(report_dict.get(cls_name, {}).get("support", 0)),
            }
            for cls_name in class_names
        },
        "confusion_matrix": cm.tolist(),
        "serious_false_negatives": serious_false_negatives,
        "y_true": y_true,
        "y_pred": y_pred,
        "probs": probs_arr.tolist(),
        "misclassified": misclassified,
    }


def save_misclassified_artifacts(
    misclassified: list[dict[str, Any]],
    output_dir: Path,
    *,
    limit: int = 20,
) -> list[dict[str, Any]]:
    """Menyimpan maks [limit] contoh salah prediksi ke JSON dan grid gambar PNG."""
    top_items = misclassified[:limit]
    json_path = output_dir / "misclassified_20.json"
    json_path.write_text(
        json.dumps(top_items, indent=2, ensure_ascii=False) + "\n",
        encoding="utf-8",
    )

    if not top_items:
        return top_items

    try:
        import matplotlib.pyplot as plt

        cols = 4
        rows = math.ceil(len(top_items) / cols)
        fig, axes = plt.subplots(rows, cols, figsize=(16, 4 * rows))
        axes_flat = np.array(axes).reshape(-1)
        for ax in axes_flat:
            ax.axis("off")

        for ax, item in zip(axes_flat, top_items):
            with Image.open(item["filepath"]) as img:
                ax.imshow(ImageOps.exif_transpose(img).convert("RGB"))
            ax.set_title(
                f"Asli: {item['true_label']}\nPred: {item['pred_label']} ({item['confidence']:.2f})",
                fontsize=10,
                color="crimson",
            )
        fig.tight_layout()
        fig.savefig(output_dir / "misclassified_20.png", dpi=140)
        plt.close(fig)
    except Exception as exc:
        print(f"Catatan: gagal membuat grid misclassified_20.png ({exc})")

    return top_items


def calibrate_thresholds(
    val_eval: dict[str, Any],
    class_names: tuple[str, ...],
) -> dict[str, Any]:
    """Mengukur distribusi confidence benar vs salah & mengusulkan ambang anti-false-positive."""
    if val_eval.get("empty"):
        return {
            "confidence_threshold": 0.68,
            "damage_alert_threshold": 0.64,
            "margin_threshold": 0.15,
            "not_building_threshold": 0.45,
        }

    probs = np.array(val_eval["probs"], dtype=np.float32)
    y_true = np.array(val_eval["y_true"], dtype=np.int32)
    y_pred = np.array(val_eval["y_pred"], dtype=np.int32)

    top1 = np.max(probs, axis=1)
    correct_mask = y_true == y_pred
    wrong_mask = ~correct_mask

    correct_mean = float(np.mean(top1[correct_mask])) if np.any(correct_mask) else 0.0
    wrong_mean = float(np.mean(top1[wrong_mask])) if np.any(wrong_mask) else 0.0

    # Usulkan ambang "tidak yakin" yang menolak prediksi ragu tanpa menjatuhkan coverage
    if np.sum(correct_mask) >= 10:
        p15_correct = float(np.percentile(top1[correct_mask], 15))
        conf_threshold = float(np.clip(round(p15_correct, 2), 0.62, 0.75))
    else:
        conf_threshold = 0.68

    # Seimbangkan sensitivitas kerusakan dengan false positive dari kelas minor
    damage_indices = [
        class_names.index(c)
        for c in ("shear_crack", "rebar_spalling", "damaged")
        if c in class_names
    ]
    if damage_indices:
        dmg_mask = np.isin(y_true, damage_indices)
        dmg_recall_anchor = (
            float(np.percentile(np.max(probs[dmg_mask][:, damage_indices], axis=1), 10))
            if np.sum(dmg_mask) >= 10
            else 0.62
        )
        minor_anchor = 0.62
        if "minor" in class_names:
            minor_idx = class_names.index("minor")
            minor_mask = y_true == minor_idx
            if np.sum(minor_mask) >= 10:
                minor_dmg_scores = np.max(probs[minor_mask][:, damage_indices], axis=1)
                minor_anchor = float(np.percentile(minor_dmg_scores, 95)) + 0.05
        blended = max(dmg_recall_anchor, minor_anchor)
        alert_threshold = float(np.clip(round(blended, 2), 0.58, 0.72))
    else:
        alert_threshold = 0.64

    print("\n=== Kalibrasi Confidence ===")
    print(f"Rata-rata confidence prediksi benar : {correct_mean:.4f}")
    print(f"Rata-rata confidence prediksi salah : {wrong_mean:.4f}")
    print(f"Usulan ambang 'tidak yakin' (<)     : {conf_threshold:.2f}")
    print(f"Usulan ambang waspada kerusakan (>=): {alert_threshold:.2f}")

    return {
        "confidence_threshold": conf_threshold,
        "damage_alert_threshold": alert_threshold,
        "margin_threshold": 0.15,
        "not_building_threshold": 0.45,
        "val_correct_mean_confidence": round(correct_mean, 4),
        "val_wrong_mean_confidence": round(wrong_mean, 4),
    }


def _export_single_tflite(
    infer_model: tf.keras.Model,
    dest_path: Path,
    *,
    quant_mode: str,
    rep_paths: list[Path],
    image_size: int,
) -> dict[str, Any]:
    """Mengekspor model Keras ke TFLite (`float16` atau `int8` representative dataset)."""
    converter = tf.lite.TFLiteConverter.from_keras_model(infer_model)
    converter.optimizations = [tf.lite.Optimize.DEFAULT]

    if quant_mode == "float16":
        converter.target_spec.supported_types = [tf.float16]
    elif quant_mode == "int8":
        def representative_dataset():
            for p in rep_paths[:200]:
                arr = _preprocess_pil_for_model(p, image_size)
                yield [np.expand_dims(arr, axis=0).astype(np.float32)]

        converter.representative_dataset = representative_dataset
        converter.target_spec.supported_ops = [tf.lite.OpsSet.TFLITE_BUILTINS_INT8]
        converter.inference_input_type = tf.int8
        converter.inference_output_type = tf.int8
        try:
            tflite_bytes = converter.convert()
            dest_path.write_bytes(tflite_bytes)
            return {
                "path": str(dest_path),
                "size_bytes": dest_path.stat().st_size,
                "size_mb": round(dest_path.stat().st_size / (1024 * 1024), 3),
                "full_int8_io": True,
            }
        except Exception as exc:
            print(
                f"Catatan: full int8 I/O fallback ke hybrid int8 ops + float32 I/O ({exc})"
            )
            converter = tf.lite.TFLiteConverter.from_keras_model(infer_model)
            converter.optimizations = [tf.lite.Optimize.DEFAULT]
            converter.representative_dataset = representative_dataset
            tflite_bytes = converter.convert()
            dest_path.write_bytes(tflite_bytes)
            return {
                "path": str(dest_path),
                "size_bytes": dest_path.stat().st_size,
                "size_mb": round(dest_path.stat().st_size / (1024 * 1024), 3),
                "full_int8_io": False,
            }
    else:
        raise ValueError(f"Mode kuantisasi tidak dikenal: {quant_mode}")

    tflite_bytes = converter.convert()
    dest_path.write_bytes(tflite_bytes)
    size_bytes = dest_path.stat().st_size
    return {
        "path": str(dest_path),
        "size_bytes": size_bytes,
        "size_mb": round(size_bytes / (1024 * 1024), 3),
    }


def _run_tflite_single(
    interpreter: tf.lite.Interpreter,
    input_details: list[dict[str, Any]],
    output_details: list[dict[str, Any]],
    float_image: np.ndarray,
) -> np.ndarray:
    """Menjalankan 1 inferensi TFLite dengan dukungan input/output float32 & int8/uint8."""
    in_det = input_details[0]
    out_det = output_details[0]

    in_tensor = np.expand_dims(float_image, axis=0)
    if in_det["dtype"] == np.int8:
        scale, zero_point = in_det["quantization"]
        scale = scale if scale != 0 else 1.0
        in_tensor = np.clip(np.round(in_tensor / scale) + zero_point, -128, 127).astype(
            np.int8
        )
    elif in_det["dtype"] == np.uint8:
        scale, zero_point = in_det["quantization"]
        scale = scale if scale != 0 else 1.0
        in_tensor = np.clip(np.round(in_tensor / scale) + zero_point, 0, 255).astype(
            np.uint8
        )
    else:
        in_tensor = in_tensor.astype(np.float32)

    interpreter.set_tensor(in_det["index"], in_tensor)
    interpreter.invoke()
    raw_out = interpreter.get_tensor(out_det["index"])[0]

    if out_det["dtype"] in (np.int8, np.uint8):
        scale, zero_point = out_det["quantization"]
        scale = scale if scale != 0 else 1.0
        return (raw_out.astype(np.float32) - zero_point) * scale
    return raw_out.astype(np.float32)


def benchmark_tflite_model(
    tflite_path: Path,
    eval_paths: list[Path],
    eval_labels: list[int],
    class_names: tuple[str, ...],
    *,
    image_size: int,
) -> dict[str, Any]:
    """Mengukur akurasi, recall kelas kerusakan, & latensi rata-rata model TFLite."""
    interpreter = tf.lite.Interpreter(model_path=str(tflite_path))
    interpreter.allocate_tensors()
    in_det = interpreter.get_input_details()
    out_det = interpreter.get_output_details()

    y_pred: list[int] = []
    latencies_ms: list[float] = []
    sample_probs: list[np.ndarray] = []

    for idx, p in enumerate(eval_paths):
        arr = _preprocess_pil_for_model(p, image_size)
        t0 = time.perf_counter()
        probs = _run_tflite_single(interpreter, in_det, out_det, arr)
        t1 = time.perf_counter()
        latencies_ms.append((t1 - t0) * 1000.0)
        y_pred.append(int(np.argmax(probs)))
        if idx < 10:
            sample_probs.append(probs)

    report = classification_report(
        eval_labels,
        y_pred,
        labels=list(range(len(class_names))),
        target_names=list(class_names),
        output_dict=True,
        zero_division=0,
    )

    return {
        "file": tflite_path.name,
        "size_mb": round(tflite_path.stat().st_size / (1024 * 1024), 3),
        "input_dtype": str(in_det[0]["dtype"]),
        "output_dtype": str(out_det[0]["dtype"]),
        "accuracy": round(float(report.get("accuracy", 0.0)), 4),
        "rebar_spalling_recall": round(
            float(report.get("rebar_spalling", {}).get("recall", 0.0)), 4
        )
        if "rebar_spalling" in class_names
        else None,
        "shear_crack_recall": round(
            float(report.get("shear_crack", {}).get("recall", 0.0)), 4
        )
        if "shear_crack" in class_names
        else None,
        "avg_latency_ms": round(float(np.mean(latencies_ms)), 2) if latencies_ms else 0.0,
        "first_10_probs": [p.tolist() for p in sample_probs],
    }


def _read_manifest_source_breakdown(manifest_csv: Path | None) -> dict[str, dict[str, int]]:
    """Membaca rincian jumlah gambar per kelas per sumber dari `dataset_manifest.csv`."""
    if manifest_csv is None or not manifest_csv.exists():
        return {}
    breakdown: dict[str, Counter[str]] = defaultdict(Counter)
    with manifest_csv.open("r", encoding="utf-8") as fh:
        for row in csv.DictReader(fh):
            breakdown[row["label"]][f"{row['source']} ({row['source_split']})"] += 1
    return {k: dict(v) for k, v in breakdown.items()}


def write_training_report(
    output_dir: Path,
    *,
    architecture: str = ARCHITECTURE,
    class_names: tuple[str, ...],
    image_size: int,
    split_counts: dict[str, dict[str, int]],
    source_breakdown: dict[str, dict[str, int]],
    val_eval: dict[str, Any],
    test_eval: dict[str, Any] | None,
    local_test_eval: dict[str, Any] | None,
    calibration: dict[str, Any],
    comparison: dict[str, Any],
    ten_sample_rows: list[dict[str, Any]],
) -> None:
    """Menulis laporan ringkas `TRAINING_REPORT.md` lengkap sesuai spesifikasi."""
    lines = [
        "# Laporan Training & Evaluasi Model SIGAP-Vision",
        "",
        f"- **Tanggal ekspor (UTC):** {datetime.now(timezone.utc).isoformat()}",
        f"- **Arsitektur:** {architecture} (`weights='imagenet'`, input `{image_size}x{image_size}x3`, normalisasi `[-1, 1]`)",
        f"- **Kelas target ({len(class_names)}):** {', '.join(class_names)}",
        "",
        "## 1. Jumlah Data per Split & Kelas",
    ]
    for split_name, counts in split_counts.items():
        if counts:
            lines.append(f"- **{split_name}:** {counts}")

    if source_breakdown:
        lines.append("\n### Rincian per Kelas & Sumber")
        for cls_name, src_map in source_breakdown.items():
            lines.append(f"- **`{cls_name}`:** {src_map}")

    def _append_eval_section(title: str, ev: dict[str, Any] | None) -> None:
        if not ev or ev.get("empty"):
            return
        lines.extend(
            [
                f"\n## {title}",
                f"- Total sampel: **{ev['total']}**",
                f"- Accuracy: **{ev['accuracy']:.4f}** | Macro F1: **{ev['macro_f1']:.4f}**",
                "- Kesalahan berbahaya (kerusakan dianggap `minor`): "
                f"`{ev.get('serious_false_negatives', {})}`",
                "",
                "| Kelas | Precision | Recall | F1 | Support |",
                "|---|---|---|---|---|",
            ]
        )
        for cls_name in class_names:
            m = ev["per_class"][cls_name]
            lines.append(
                f"| `{cls_name}` | {m['precision']:.4f} | {m['recall']:.4f} | {m['f1']:.4f} | {m['support']} |"
            )

    _append_eval_section("2. Metrik Evaluasi Validation", val_eval)
    _append_eval_section("3. Metrik Evaluasi Test Split Sumber", test_eval)
    _append_eval_section("4. Metrik Evaluasi Test Lokal Foto HP", local_test_eval)

    lines.extend(
        [
            "\n## 5. Kalibrasi Ambang Confidence",
            f"- Ambang tidak yakin (`confidence_threshold`): **`{calibration['confidence_threshold']}`**",
            f"- Ambang waspada kelas kerusakan (`damage_alert_threshold`): **`{calibration['damage_alert_threshold']}`**",
            f"- Ambang margin (`margin_threshold`): **`{calibration['margin_threshold']}`**",
            "",
            "## 6. Perbandingan TFLite float16 vs int8",
            "",
            "| Varian | Ukuran (MB) | Input/Output Dtype | Accuracy | Recall `rebar_spalling` | Recall `shear_crack` | Latensi (ms/img) |",
            "|---|---|---|---|---|---|---|",
        ]
    )
    for key in ("float16", "int8"):
        c = comparison[key]
        lines.append(
            f"| `{c['file']}` | {c['size_mb']} | {c['input_dtype']} / {c['output_dtype']} | "
            f"{c['accuracy']} | {c.get('rebar_spalling_recall', '-')} | "
            f"{c.get('shear_crack_recall', '-')} | {c['avg_latency_ms']} |"
        )

    lines.extend(
        [
            "\n### Uji Inferensi TFLite pada 10 Gambar",
            "",
            "| Berkas | Kelas Asli | Pred float16 (Skor) | Pred int8 (Skor) |",
            "|---|---|---|---|",
        ]
    )
    for row in ten_sample_rows:
        lines.append(
            f"| `{row['filename']}` | `{row['true_label']}` | "
            f"`{row['float16_pred']}` ({row['float16_conf']:.3f}) | "
            f"`{row['int8_pred']}` ({row['int8_conf']:.3f}) |"
        )

    lines.extend(
        [
            "\n## 7. Keterbatasan & Risiko Domain Shift",
            "- **Dominasi data luar negeri & jembatan:** sumber `elliemci/building_damages` dan `Voxel51/dacl10k` didominasi bangunan beton/jembatan dari luar negeri, berbeda material dengan rumah bata merah berplester tipikal di Kota Padang/Indonesia.",
            "- **Ketergantungan sudut & pencahayaan:** foto gelap, jarak terlalu jauh, atau tertutup puing dapat menurunkan recall retak geser halus.",
            "- **Skop triase visual:** model hanya menilai pola permukaan yang tampak pada foto, bukan kondisi pondasi atau kekuatan tulangan tersembunyi.",
            "",
            "## 8. Batasan Produk (Wajib)",
            f"> {PRODUCT_LIMITATIONS_TEXT}",
        ]
    )

    (output_dir / "TRAINING_REPORT.md").write_text(
        "\n".join(lines) + "\n",
        encoding="utf-8",
    )


def parse_args() -> argparse.Namespace:
    """Membaca argumen CLI untuk menjalankan training, evaluasi, dan ekspor."""
    parser = argparse.ArgumentParser(
        description="Training & ekspor TFLite (float16 + int8) SIGAP-Vision."
    )
    parser.add_argument("--train-dir", type=Path, required=True)
    parser.add_argument("--val-dir", type=Path, required=True)
    parser.add_argument("--test-dir", type=Path, default=None)
    parser.add_argument("--local-test-dir", type=Path, default=None)
    parser.add_argument("--manifest-csv", type=Path, default=None)
    parser.add_argument("--output-dir", type=Path, default=Path("artifacts"))
    parser.add_argument(
        "--image-size",
        type=int,
        default=320,
        choices=ALLOWED_IMAGE_SIZES,
    )
    parser.add_argument(
        "--backbone",
        type=str,
        default=DEFAULT_BACKBONE,
        choices=ALLOWED_BACKBONES,
    )
    parser.add_argument("--augment-multiplier", type=int, default=2)
    parser.add_argument("--batch-size", type=int, default=16)
    parser.add_argument("--stage1-epochs", type=int, default=10)
    parser.add_argument("--stage2-epochs", type=int, default=16)
    parser.add_argument("--seed", type=int, default=42)
    return parser.parse_args()


def run_training(
    *,
    train_dir: Path,
    val_dir: Path,
    test_dir: Path | None = None,
    local_test_dir: Path | None = None,
    manifest_csv: Path | None = None,
    output_dir: Path = Path("artifacts"),
    image_size: int = 320,
    backbone: str = DEFAULT_BACKBONE,
    augment_multiplier: int = 2,
    batch_size: int = 16,
    stage1_epochs: int = 10,
    stage2_epochs: int = 16,
    seed: int = 42,
) -> dict[str, Any]:
    """Menjalankan training, evaluasi multi-split, kalibrasi, & ekspor TFLite."""
    if image_size not in ALLOWED_IMAGE_SIZES:
        raise ValueError(
            f"image_size harus salah satu dari {ALLOWED_IMAGE_SIZES}, bukan {image_size}."
        )
    if backbone not in ALLOWED_BACKBONES:
        raise ValueError(
            f"backbone harus salah satu dari {ALLOWED_BACKBONES}, bukan {backbone}."
        )
    architecture = BACKBONE_NAMES[backbone]

    class_names = resolve_class_names(train_dir)
    split_counts = {
        "train": count_split_images(train_dir, class_names),
        "val": count_split_images(val_dir, class_names),
        "test": count_split_images(test_dir, class_names),
        "local_test": count_split_images(local_test_dir, class_names),
    }
    print("Kelas aktif:", class_names)
    print("Arsitektur aktif:", architecture, f"| resolusi: {image_size}x{image_size}")
    print("Distribusi split:", split_counts)
    validate_non_empty_splits(split_counts["train"], split_counts["val"], class_names)

    train_ds = load_directory_dataset(
        train_dir,
        class_names,
        image_size=image_size,
        batch_size=batch_size,
        shuffle=True,
        seed=seed,
        augment_multiplier=max(1, augment_multiplier),
    )
    val_ds = load_directory_dataset(
        val_dir,
        class_names,
        image_size=image_size,
        batch_size=batch_size,
        shuffle=False,
        seed=seed,
    )

    class_weights = compute_balanced_class_weights(split_counts["train"], class_names)
    print("Class weights:", class_weights)

    gc.collect()
    model, backbone_model = build_model(
        image_size=image_size,
        num_classes=len(class_names),
        backbone_variant=backbone,
    )
    train_two_stage(
        model,
        backbone_model,
        train_ds,
        val_ds,
        class_weights,
        stage1_epochs=stage1_epochs,
        stage2_epochs=stage2_epochs,
    )

    infer_model = build_inference_model(
        model,
        backbone_model,
        image_size=image_size,
    )

    output_dir.mkdir(parents=True, exist_ok=True)
    val_eval = evaluate_split(
        infer_model,
        val_dir,
        class_names,
        split_label="validation",
        image_size=image_size,
        batch_size=batch_size,
    )
    has_test = bool(
        test_dir and test_dir.exists() and sum(split_counts["test"].values()) > 0
    )
    test_eval = (
        evaluate_split(
            infer_model,
            test_dir,
            class_names,
            split_label="test_source",
            image_size=image_size,
            batch_size=batch_size,
        )
        if has_test
        else None
    )
    has_local_test = bool(
        local_test_dir
        and local_test_dir.exists()
        and sum(split_counts["local_test"].values()) > 0
    )
    local_test_eval = (
        evaluate_split(
            infer_model,
            local_test_dir,
            class_names,
            split_label="local_test_my_photos",
            image_size=image_size,
            batch_size=batch_size,
        )
        if has_local_test
        else None
    )

    combined_misclassified = []
    if local_test_eval and not local_test_eval.get("empty"):
        combined_misclassified.extend(local_test_eval["misclassified"])
    if test_eval and not test_eval.get("empty"):
        combined_misclassified.extend(test_eval["misclassified"])
    combined_misclassified.extend(val_eval.get("misclassified", []))
    save_misclassified_artifacts(combined_misclassified, output_dir, limit=20)

    calibration = calibrate_thresholds(val_eval, class_names)

    train_paths, _ = _list_split_image_paths(train_dir, class_names)
    rng = np.random.default_rng(seed)
    rep_indices = rng.permutation(len(train_paths))[:200]
    rep_paths = [train_paths[int(i)] for i in rep_indices]

    f16_path = output_dir / "sigap_vision_v1_float16.tflite"
    int8_path = output_dir / "sigap_vision_v1_int8.tflite"
    f16_info = _export_single_tflite(
        infer_model,
        f16_path,
        quant_mode="float16",
        rep_paths=rep_paths,
        image_size=image_size,
    )
    int8_info = _export_single_tflite(
        infer_model,
        int8_path,
        quant_mode="int8",
        rep_paths=rep_paths,
        image_size=image_size,
    )

    eval_split_dir = test_dir if has_test and test_dir is not None else val_dir
    eval_paths, eval_labels = _list_split_image_paths(eval_split_dir, class_names)
    bench_f16 = benchmark_tflite_model(
        f16_path,
        eval_paths,
        eval_labels,
        class_names,
        image_size=image_size,
    )
    bench_int8 = benchmark_tflite_model(
        int8_path,
        eval_paths,
        eval_labels,
        class_names,
        image_size=image_size,
    )

    sample_indices: list[int] = []
    for c_idx in range(len(class_names)):
        cls_positions = [i for i, lbl in enumerate(eval_labels) if lbl == c_idx]
        sample_indices.extend(cls_positions[:3])
    sample_indices = sample_indices[:10]

    ten_sample_rows: list[dict[str, Any]] = []
    interp_f16 = tf.lite.Interpreter(model_path=str(f16_path))
    interp_f16.allocate_tensors()
    interp_int8 = tf.lite.Interpreter(model_path=str(int8_path))
    interp_int8.allocate_tensors()

    print("\n=== Uji Inferensi TFLite pada 10 Gambar ===")
    for idx in sample_indices:
        p = eval_paths[idx]
        arr = _preprocess_pil_for_model(p, image_size)
        p16 = _run_tflite_single(
            interp_f16,
            interp_f16.get_input_details(),
            interp_f16.get_output_details(),
            arr,
        )
        p8 = _run_tflite_single(
            interp_int8,
            interp_int8.get_input_details(),
            interp_int8.get_output_details(),
            arr,
        )
        i16 = int(np.argmax(p16))
        i8 = int(np.argmax(p8))
        row = {
            "filename": p.name,
            "true_label": class_names[eval_labels[idx]],
            "float16_pred": class_names[i16],
            "float16_conf": float(p16[i16]),
            "int8_pred": class_names[i8],
            "int8_conf": float(p8[i8]),
        }
        ten_sample_rows.append(row)
        print(row)

    labels_path = output_dir / "sigap_vision_labels.txt"
    labels_path.write_text("\n".join(class_names) + "\n", encoding="utf-8")

    comparison = {
        "float16": {k: v for k, v in bench_f16.items() if k != "first_10_probs"},
        "int8": {k: v for k, v in bench_int8.items() if k != "first_10_probs"},
        "export_details": {"float16": f16_info, "int8": int8_info},
    }

    metadata = {
        "model_version": MODEL_VERSION,
        "architecture": architecture,
        "input_size": image_size,
        "normalization": NORMALIZATION_MODE,
        "confidence_threshold": calibration["confidence_threshold"],
        "damage_alert_threshold": calibration["damage_alert_threshold"],
        "margin_threshold": calibration["margin_threshold"],
        "not_building_threshold": calibration["not_building_threshold"],
        "classes": list(class_names),
        "exported_at_utc": datetime.now(timezone.utc).isoformat(),
        "product_limitations": PRODUCT_LIMITATIONS_TEXT,
        "metrics": {
            "validation": {
                k: v
                for k, v in val_eval.items()
                if k not in {"y_true", "y_pred", "probs", "misclassified"}
            },
            "test_source": {
                k: v
                for k, v in (test_eval or {}).items()
                if k not in {"y_true", "y_pred", "probs", "misclassified"}
            },
            "local_test": {
                k: v
                for k, v in (local_test_eval or {}).items()
                if k not in {"y_true", "y_pred", "probs", "misclassified"}
            },
        },
        "tflite_comparison": comparison,
    }
    (output_dir / "sigap_vision_metadata.json").write_text(
        json.dumps(metadata, indent=2, ensure_ascii=False) + "\n",
        encoding="utf-8",
    )

    source_breakdown = _read_manifest_source_breakdown(manifest_csv)
    write_training_report(
        output_dir,
        architecture=architecture,
        class_names=class_names,
        image_size=image_size,
        split_counts=split_counts,
        source_breakdown=source_breakdown,
        val_eval=val_eval,
        test_eval=test_eval,
        local_test_eval=local_test_eval,
        calibration=calibration,
        comparison=comparison,
        ten_sample_rows=ten_sample_rows,
    )
    print(f"\nSelesai! Seluruh keluaran tersimpan di: {output_dir}")
    gc.collect()
    return {
        "metadata": metadata,
        "comparison": comparison,
        "ten_sample_rows": ten_sample_rows,
        "output_dir": str(output_dir),
    }


def main() -> None:
    """Entry point CLI yang mendelegasikan eksekusi ke [run_training]."""
    args = parse_args()
    run_training(
        train_dir=args.train_dir,
        val_dir=args.val_dir,
        test_dir=args.test_dir,
        local_test_dir=args.local_test_dir,
        manifest_csv=args.manifest_csv,
        output_dir=args.output_dir,
        image_size=args.image_size,
        backbone=args.backbone,
        augment_multiplier=args.augment_multiplier,
        batch_size=args.batch_size,
        stage1_epochs=args.stage1_epochs,
        stage2_epochs=args.stage2_epochs,
        seed=args.seed,
    )


if __name__ == "__main__":
    os.environ.setdefault("TF_CPP_MIN_LOG_LEVEL", "2")
    main()

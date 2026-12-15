"""Pipeline kurasi, inspeksi skema, deduplikasi, dan split dataset SIGAP-Vision.

Dirancang tahan banting untuk Google Colab Python 3.13 tanpa mengarang label,
kolom, atau angka. Seluruh sumber eksternal mengikuti aturan ketat:
  1. HF `elliemci/building_damages` (CC BY 4.0, gated; butuh HF token) —
     memiliki 3 lapis pemuatan (Parquet branch -> script legacy -> snapshot COCO)
     agar tetap berjalan mulus baik di `datasets>=4.0` maupun `datasets<4.0`.
  2. HF `Voxel51/dacl10k` via fiftyone (CC BY 4.0; hanya ExposedRebars <= 500).
  3. (Opsional) Φ-Net Task 7 dari Google Drive jika zip sudah diunggah.
  4. `not_building`: torchvision DTD (kecuali tekstur retak/lubang, maks 300), Flowers102,
     OxfordIIITPet (~200), STL10 (~200), sklearn LFW (~150), + my_photos/not_building.
  5. Foto lokal Drive `my_photos/{minor,shear_crack,rebar_spalling}` hanya untuk
     `local_test` (TIDAK pernah masuk ke training).
"""

from __future__ import annotations

import csv
import json
import os
import random
import shutil
import zipfile
from collections import Counter, defaultdict
from pathlib import Path
from typing import TYPE_CHECKING, Any

if TYPE_CHECKING:
    from PIL import Image

CLASSES: tuple[str, ...] = ("minor", "shear_crack", "rebar_spalling", "not_building")
DAMAGE_CLASSES: tuple[str, ...] = ("shear_crack", "rebar_spalling")
MIN_DAMAGE_SAMPLES = 300

MAX_THUMBNAIL_SIDE = 512
JPEG_QUALITY = 92
PHASH_HAMMING_THRESHOLD = 5

ELLIEMCI_REPO = "elliemci/building_damages"
DACL10K_REPO = "Voxel51/dacl10k"
DACL10K_EXPOSED_REBARS_CAP = 500
DTD_NOT_BUILDING_CAP = 300

DTD_EXCLUDED_CLASSES: frozenset[str] = frozenset(
    {
        "cracked",
        "potholed",
        "pitted",
        "porous",
        "stained",
        "blotchy",
        "bumpy",
    }
)

# Pemetaan label asli elliemci -> kelas target SIGAP-Vision
ELLIEMCI_KEEP_MAP: dict[str, str] = {
    "undamage": "minor",
    "undamaged": "minor",
    "shear": "shear_crack",
}

ELLIEMCI_DROP_LABELS: frozenset[str] = frozenset(
    {
        "severerotation",
        "minorrotation",
        "moderaterotation",
        "cracks",
        "combined damage",
        "combined_damage",
        "flexural",
        "water",
    }
)

IMAGE_EXTS: frozenset[str] = frozenset({".jpg", ".jpeg", ".png", ".webp", ".bmp"})

DEFAULT_SOURCE_META: dict[str, dict[str, str]] = {
    "elliemci/building_damages": {
        "url": "https://huggingface.co/datasets/elliemci/building_damages",
        "license": "CC BY 4.0",
    },
    "Voxel51/dacl10k": {
        "url": "https://huggingface.co/datasets/Voxel51/dacl10k",
        "license": "CC BY 4.0",
    },
    "phi_net_task7": {
        "url": "Google Drive (Φ-Net Task 7 — pengguna)",
        "license": "Sesuai lisensi Φ-Net resmi",
    },
    "torchvision_dtd": {
        "url": "https://www.robots.ox.ac.uk/~vgg/data/dtd/",
        "license": "Riset / Non-komersial (VGG Oxford DTD)",
    },
    "torchvision_flowers102": {
        "url": "https://www.robots.ox.ac.uk/~vgg/data/flowers/102/",
        "license": "Oxford Flowers 102 (akademik/riset)",
    },
    "torchvision_oxford_iiit_pet": {
        "url": "https://www.robots.ox.ac.uk/~vgg/data/pets/",
        "license": "CC BY-SA 4.0",
    },
    "torchvision_stl10": {
        "url": "https://cs.stanford.edu/~acoates/stl10/",
        "license": "STL-10 (Stanford / ImageNet turunan)",
    },
    "sklearn_lfw": {
        "url": "https://vis-www.cs.umass.edu/lfw/",
        "license": "LFW (penggunaan akademik/riset)",
    },
    "my_photos": {
        "url": "Koleksi foto HP lokal pengguna di Google Drive",
        "license": "Milik pengguna proyek SIGAP",
    },
}


def _normalize_label_token(raw: Any) -> str:
    """Menormalisasi token label asli untuk pencocokan kamus pemetaan."""
    return str(raw).strip().lower().replace("-", " ")


def _extract_elliemci_schema_info(ds: Any) -> dict[str, Any]:
    """Mendeteksi kolom gambar, objek, dan nama kategori aktual di `elliemci`."""
    first_split = next(iter(ds.keys()))
    split_obj = ds[first_split]

    if isinstance(split_obj, dict) and split_obj.get("__coco_fallback__"):
        return {
            "splits": list(ds.keys()),
            "features_repr": {
                k: f"COCO JSON (categories={ds[k].get('categories', [])})"
                for k in ds.keys()
            },
            "image_col": "image_path",
            "objects_col": "labels",
            "cat_subfield": "label",
            "category_names": None,
            "is_coco_fallback": True,
        }

    features = split_obj.features
    feature_keys = list(features.keys())

    image_col = "image" if "image" in features else None
    if image_col is None:
        for key in feature_keys:
            if "image" in key.lower():
                image_col = key
                break

    objects_col = None
    for candidate in ("objects", "annotations", "bboxes", "labels"):
        if candidate in features:
            objects_col = candidate
            break

    category_names: list[str] | None = None
    cat_subfield = "category"

    if objects_col is not None:
        feat = features[objects_col]
        inner = getattr(feat, "feature", feat)
        if isinstance(inner, dict):
            for sub in ("category", "category_id", "label", "class", "name"):
                if sub in inner:
                    cat_subfield = sub
                    sub_feat = inner[sub]
                    if hasattr(sub_feat, "names") and sub_feat.names:
                        category_names = list(sub_feat.names)
                    break
        elif hasattr(feat, "names") and feat.names:
            category_names = list(feat.names)

    return {
        "splits": list(ds.keys()),
        "features_repr": {k: str(ds[k].features) for k in ds.keys()},
        "image_col": image_col,
        "objects_col": objects_col,
        "cat_subfield": cat_subfield,
        "category_names": category_names,
        "is_coco_fallback": False,
    }


def _extract_row_category_labels(
    row: dict[str, Any],
    schema: dict[str, Any],
) -> list[str]:
    """Mengambil daftar string label kategori seluruh objek pada satu baris `elliemci`."""
    if schema.get("is_coco_fallback"):
        return [str(lbl) for lbl in row.get("labels", [])]

    objects_col = schema["objects_col"]
    cat_subfield = schema["cat_subfield"]
    category_names = schema["category_names"]

    if objects_col is None or objects_col not in row:
        return []

    raw_objects = row[objects_col]
    raw_ids: list[Any] = []
    if isinstance(raw_objects, dict):
        vals = raw_objects.get(cat_subfield, [])
        if isinstance(vals, list):
            raw_ids = vals
        elif vals is not None:
            raw_ids = [vals]
    elif isinstance(raw_objects, list):
        for item in raw_objects:
            if isinstance(item, dict) and cat_subfield in item:
                raw_ids.append(item[cat_subfield])
            else:
                raw_ids.append(item)
    elif raw_objects is not None:
        raw_ids = [raw_objects]

    labels: list[str] = []
    for item in raw_ids:
        if isinstance(item, int) and category_names and 0 <= item < len(category_names):
            labels.append(str(category_names[item]))
        else:
            labels.append(str(item))
    return labels


def _parse_coco_snapshot_to_splits(snapshot_dir: Path) -> dict[str, Any]:
    """Mengurai hasil `snapshot_download` berformat COCO JSON/ZIP menjadi dict split."""
    # Ekstrak arsip zip bila ada di dalam repo snapshot
    for zf_path in sorted(snapshot_dir.rglob("*.zip")):
        target_dir = zf_path.parent / f"_unzipped_{zf_path.stem}"
        if not target_dir.exists():
            with zipfile.ZipFile(zf_path, "r") as zf:
                zf.extractall(target_dir)

    all_images_by_name: dict[str, list[Path]] = defaultdict(list)
    for img_p in snapshot_dir.rglob("*"):
        if img_p.is_file() and img_p.suffix.lower() in IMAGE_EXTS:
            all_images_by_name[img_p.name].append(img_p)

    coco_splits: dict[str, Any] = {}
    for json_p in sorted(snapshot_dir.rglob("*.json")):
        try:
            payload = json.loads(json_p.read_text(encoding="utf-8"))
        except Exception:
            continue
        if not isinstance(payload, dict):
            continue
        if not {"images", "annotations", "categories"}.issubset(payload.keys()):
            continue

        cat_map = {
            int(c["id"]): str(c["name"])
            for c in payload.get("categories", [])
            if "id" in c and "name" in c
        }
        anns_by_img: dict[int, list[str]] = defaultdict(list)
        for ann in payload.get("annotations", []):
            if "image_id" in ann and "category_id" in ann:
                cat_name = cat_map.get(int(ann["category_id"]))
                if cat_name is not None:
                    anns_by_img[int(ann["image_id"])].append(cat_name)

        split_hint = "train"
        joined = "/".join(p.lower() for p in json_p.parts)
        if "val" in joined or "valid" in joined:
            split_hint = "validation"
        elif "test" in joined:
            split_hint = "test"
        while split_hint in coco_splits:
            split_hint = f"{split_hint}_extra"

        rows: list[dict[str, Any]] = []
        json_dir = json_p.parent
        for img_info in payload.get("images", []):
            img_id = int(img_info["id"])
            file_name = str(img_info.get("file_name", ""))
            resolved: Path | None = None
            direct = json_dir / file_name
            if direct.is_file():
                resolved = direct
            else:
                basename = Path(file_name).name
                candidates = all_images_by_name.get(basename, [])
                if len(candidates) == 1:
                    resolved = candidates[0]
                elif candidates:
                    # Utamakan kandidat yang berada di subfolder dengan nama split yang cocok
                    matched = [c for c in candidates if split_hint.split("_")[0] in str(c).lower()]
                    resolved = matched[0] if matched else candidates[0]
            if resolved is None:
                continue
            rows.append(
                {
                    "image_path": str(resolved),
                    "labels": anns_by_img.get(img_id, []),
                }
            )

        coco_splits[split_hint] = {
            "__coco_fallback__": True,
            "categories": list(cat_map.values()),
            "rows": rows,
            "source_json": str(json_p),
        }

    if not coco_splits:
        raise RuntimeError(
            "Snapshot repo elliemci/building_damages tidak memuat berkas COCO JSON "
            "(images/annotations/categories) yang valid."
        )
    return coco_splits


def _load_elliemci_resilient(hf_token: str | None) -> tuple[Any, str]:
    """Memuat `elliemci/building_damages` lewat 3 lapis agar tahan error `datasets>=4.0`.

    Urutan prioritas:
      1. Parquet branch (`refs/convert/parquet`) — bekerja di `datasets>=4.0`.
      2. `load_dataset(..., trust_remote_code=True)` — bekerja di `datasets<4.0`.
      3. `snapshot_download` + parsing COCO JSON/ZIP langsung — tanpa script loader.
    """
    from datasets import load_dataset
    from huggingface_hub import HfApi, snapshot_download

    # Lapis 1: cek refs/convert/parquet terlebih dahulu
    try:
        api = HfApi(token=hf_token)
        parquet_files = api.list_repo_files(
            repo_id=ELLIEMCI_REPO,
            repo_type="dataset",
            revision="refs/convert/parquet",
        )
        pq_by_split: dict[str, list[str]] = defaultdict(list)
        for fp in parquet_files:
            if fp.endswith(".parquet"):
                parts = Path(fp).parts
                split_name = "train"
                for p in parts:
                    pl = p.lower()
                    if pl in {"train", "validation", "val", "test"}:
                        split_name = "validation" if pl == "val" else pl
                        break
                    if pl.startswith("train"):
                        split_name = "train"
                        break
                    if pl.startswith("val"):
                        split_name = "validation"
                        break
                    if pl.startswith("test"):
                        split_name = "test"
                        break
                pq_by_split[split_name].append(
                    f"hf://datasets/{ELLIEMCI_REPO}@refs/convert/parquet/{fp}"
                )
        if pq_by_split:
            ds = load_dataset(
                "parquet",
                data_files=dict(pq_by_split),
                token=hf_token,
            )
            return ds, "Lapis 1 (refs/convert/parquet)"
    except Exception as exc:
        print(f"Info: Lapis 1 parquet branch dilewati ({exc})")

    # Lapis 2: load_dataset dengan trust_remote_code (untuk datasets<4.0)
    try:
        ds = load_dataset(
            ELLIEMCI_REPO,
            token=hf_token,
            trust_remote_code=True,
        )
        return ds, "Lapis 2 (load_dataset legacy script)"
    except Exception as exc:
        print(f"Info: Lapis 2 load_dataset script dilewati ({exc})")

    # Lapis 3: snapshot_download + parser COCO JSON/ZIP langsung
    print("Mengunduh snapshot elliemci/building_damages untuk parsing COCO langsung...")
    snap_path = Path(
        snapshot_download(
            repo_id=ELLIEMCI_REPO,
            repo_type="dataset",
            token=hf_token,
        )
    )
    coco_ds = _parse_coco_snapshot_to_splits(snap_path)
    return coco_ds, "Lapis 3 (snapshot_download + COCO JSON fallback)"


def _iter_elliemci_split_rows(split_obj: Any) -> Any:
    """Mengiterasi baris baik dari HuggingFace Dataset maupun dict COCO fallback."""
    if isinstance(split_obj, dict) and split_obj.get("__coco_fallback__"):
        return split_obj["rows"]
    return split_obj


def _len_elliemci_split(split_obj: Any) -> int:
    """Mengembalikan jumlah baris satu split `elliemci`."""
    if isinstance(split_obj, dict) and split_obj.get("__coco_fallback__"):
        return len(split_obj["rows"])
    return len(split_obj)


def inspect_elliemci_dataset(hf_token: str | None = None) -> dict[str, Any]:
    """Memuat `elliemci/building_damages`, mencetak skema aktual, dan menghitung kelas.

    Tidak mengubah atau menyalin gambar apa pun — hanya inspeksi.
    """
    ds, loader_used = _load_elliemci_resilient(hf_token)
    print(f"=== Skema Aktual: {ELLIEMCI_REPO} [{loader_used}] ===")
    schema = _extract_elliemci_schema_info(ds)
    for split_name in ds.keys():
        split_obj = ds[split_name]
        print(
            f"Split '{split_name}' ({_len_elliemci_split(split_obj)} baris): "
            f"{schema['features_repr'].get(split_name)}"
        )

    raw_object_counts: Counter[str] = Counter()
    image_label_combo_counts: Counter[str] = Counter()
    split_counts: dict[str, int] = {}

    for split_name in ds.keys():
        split_obj = ds[split_name]
        split_counts[split_name] = _len_elliemci_split(split_obj)
        for row in _iter_elliemci_split_rows(split_obj):
            labels = _extract_row_category_labels(row, schema)
            if not labels:
                image_label_combo_counts["<no_objects>"] += 1
                continue
            unique_norm = sorted({_normalize_label_token(lbl) for lbl in labels})
            for lbl in unique_norm:
                raw_object_counts[lbl] += 1
            combo_key = (
                unique_norm[0]
                if len(unique_norm) == 1
                else f"MIXED:{'+'.join(unique_norm)}"
            )
            image_label_combo_counts[combo_key] += 1

    print("\nJumlah gambar yang memuat label asli (per split & kombinasi):")
    print("Split counts:", split_counts)
    print("Per label asli (gambar mengandung label):", dict(raw_object_counts))
    print("Per kombinasi label gambar:", dict(image_label_combo_counts))

    return {
        "repo": ELLIEMCI_REPO,
        "loader_used": loader_used,
        "schema": schema,
        "split_counts": split_counts,
        "raw_object_counts": dict(raw_object_counts),
        "image_label_combo_counts": dict(image_label_combo_counts),
        "dataset": ds,
    }


def _detect_dacl_label_fields(dataset: Any) -> list[str]:
    """Mencari seluruh field anotasi label pada dataset FiftyOne `Voxel51/dacl10k`."""
    schema = dataset.get_field_schema()
    preferred = ("polylines", "detections", "classifications", "ground_truth", "labels")
    found: list[str] = [name for name in preferred if name in schema]
    for name, field in schema.items():
        if name in found or name in {"id", "filepath", "tags", "metadata"}:
            continue
        if "Label" in str(type(field)) or "EmbeddedDocument" in str(field):
            found.append(name)
    return found


def _extract_fiftyone_sample_labels(sample: Any, field_names: list[str]) -> list[str]:
    """Mengambil seluruh string label dari daftar field sample FiftyOne."""
    collected: list[str] = []
    for field_name in field_names:
        val = sample[field_name]
        if val is None:
            continue
        matched_container = False
        for attr in ("polylines", "detections", "classifications"):
            items = getattr(val, attr, None)
            if items is not None:
                matched_container = True
                for item in items:
                    lbl = getattr(item, "label", None)
                    if lbl is not None and str(lbl).strip():
                        collected.append(str(lbl).strip())
        if not matched_container:
            single_label = getattr(val, "label", None)
            if single_label is not None and str(single_label).strip():
                collected.append(str(single_label).strip())
    return collected


def inspect_dacl10k_dataset(
    *,
    dataset_name: str = "sigap_dacl10k",
    max_samples: int | None = None,
    hf_token: str | None = None,
) -> dict[str, Any]:
    """Memuat `Voxel51/dacl10k` via fiftyone, mencetak skema, dan menghitung label."""
    import fiftyone as fo
    from fiftyone.utils.huggingface import load_from_hub

    # Nonaktifkan validasi DB ketat agar tidak timeout di container Google Colab
    fo.config.database_validation = False
    if hf_token:
        os.environ.setdefault("HF_TOKEN", hf_token)

    print("Memuat Voxel51/dacl10k via FiftyOne (unduhan awal bisa 1-3 menit)...")
    if fo.dataset_exists(dataset_name):
        dataset = fo.load_dataset(dataset_name)
    else:
        kwargs: dict[str, Any] = {"dataset_name": dataset_name}
        if max_samples is not None:
            kwargs["max_samples"] = max_samples
        dataset = load_from_hub(DACL10K_REPO, **kwargs)

    print(f"=== Skema Aktual: {DACL10K_REPO} ===")
    print(dataset)

    label_fields = _detect_dacl_label_fields(dataset)
    print(f"Field label terdeteksi: {label_fields}")

    label_counts: Counter[str] = Counter()
    if label_fields:
        for sample in dataset.iter_samples(progress=False):
            unique_labels = set(_extract_fiftyone_sample_labels(sample, label_fields))
            for lbl in unique_labels:
                label_counts[lbl] += 1

    print("Jumlah gambar per label asli dacl10k:", dict(label_counts))
    return {
        "repo": DACL10K_REPO,
        "total_samples": len(dataset),
        "label_fields": label_fields,
        "label_counts": dict(label_counts),
        "dataset": dataset,
    }


def inspect_optional_phi_net(phi_net_path: Path | None) -> dict[str, Any]:
    """Memeriksa ketersediaan opsional Φ-Net Task 7 (tidak dikerjakan jika belum ada)."""
    if phi_net_path is None or not phi_net_path.exists():
        print("=== Φ-Net Task 7: Tidak ditemukan (opsional, dilewati) ===")
        return {"available": False, "counts": {}}

    counts: Counter[str] = Counter()
    if phi_net_path.is_file() and phi_net_path.suffix.lower() == ".zip":
        with zipfile.ZipFile(phi_net_path, "r") as zf:
            for member in zf.namelist():
                p = Path(member)
                if p.suffix.lower() in IMAGE_EXTS and len(p.parts) >= 2:
                    counts[p.parent.name] += 1
    elif phi_net_path.is_dir():
        for p in phi_net_path.rglob("*"):
            if p.is_file() and p.suffix.lower() in IMAGE_EXTS:
                counts[p.parent.name] += 1

    print("=== Skema Aktual: Φ-Net Task 7 (Opsional) ===")
    print("Path:", phi_net_path)
    print("Jumlah file per folder:", dict(counts))
    return {"available": True, "path": str(phi_net_path), "counts": dict(counts)}


def inspect_local_my_photos(my_photos_dir: Path | None) -> dict[str, Any]:
    """Memeriksa folder `my_photos/` di Google Drive untuk local_test & not_building."""
    if my_photos_dir is None or not my_photos_dir.exists():
        print("=== my_photos/: Tidak ditemukan di Drive (opsional) ===")
        return {"available": False, "counts": {}}

    counts: dict[str, int] = {}
    for cls_name in CLASSES:
        cls_dir = my_photos_dir / cls_name
        if cls_dir.is_dir():
            files = [
                p
                for p in cls_dir.rglob("*")
                if p.is_file() and p.suffix.lower() in IMAGE_EXTS
            ]
            counts[cls_name] = len(files)
        else:
            counts[cls_name] = 0

    print("=== Skema Aktual: my_photos/ (Google Drive) ===")
    print("Path:", my_photos_dir)
    print("Jumlah foto lokal per kelas:", counts)
    return {"available": True, "path": str(my_photos_dir), "counts": counts}


class _GlobalPhashDeduplicator:
    """Pelacak perceptual hash untuk mencegah gambar duplikat masuk dataset."""

    def __init__(self, hamming_threshold: int = PHASH_HAMMING_THRESHOLD) -> None:
        self.threshold = hamming_threshold
        self._hashes: list[Any] = []
        self.duplicates_dropped = 0

    def is_duplicate_and_register(self, phash_hex: str) -> bool:
        """Mengembalikan True jika jarak Hamming ke gambar terdahulu <= threshold."""
        import imagehash

        candidate = imagehash.hex_to_hash(phash_hex)
        for existing in self._hashes:
            if (candidate - existing) <= self.threshold:
                self.duplicates_dropped += 1
                return True
        self._hashes.append(candidate)
        return False


def _add_image_record(
    *,
    pil_img: Image.Image,
    target_label: str,
    source_name: str,
    source_split: str,
    original_label: str,
    dest_dir: Path,
    file_stem: str,
    deduper: _GlobalPhashDeduplicator,
    manifest: list[dict[str, str]],
) -> bool:
    """Memvalidasi gambar, mengecek duplikat phash, lalu menyimpan thumbnail JPEG."""
    import imagehash
    from PIL import Image, ImageOps

    try:
        oriented = ImageOps.exif_transpose(pil_img).convert("RGB")
        oriented.thumbnail(
            (MAX_THUMBNAIL_SIDE, MAX_THUMBNAIL_SIDE),
            Image.Resampling.LANCZOS,
        )
        phash_hex = str(imagehash.phash(oriented))
    except Exception:
        return False

    if deduper.is_duplicate_and_register(phash_hex):
        return False

    dest_path = dest_dir / f"{file_stem}.jpg"
    dest_path.parent.mkdir(parents=True, exist_ok=True)
    try:
        oriented.save(dest_path, format="JPEG", quality=JPEG_QUALITY, optimize=True)
    except Exception:
        return False

    manifest.append(
        {
            "filepath": str(dest_path),
            "label": target_label,
            "source": source_name,
            "source_split": source_split,
            "original_label": original_label,
            "phash": phash_hex,
        }
    )
    return True


def _collect_elliemci(
    inspect_res: dict[str, Any],
    dataset_dir: Path,
    deduper: _GlobalPhashDeduplicator,
    manifest: list[dict[str, str]],
) -> dict[str, int]:
    """Menyusun gambar `elliemci/building_damages` sesuai aturan pemetaan ketat."""
    from PIL import Image

    ds = inspect_res["dataset"]
    schema = inspect_res["schema"]
    image_col = schema["image_col"]
    if image_col is None:
        raise ValueError("Kolom gambar pada elliemci/building_damages tidak terdeteksi.")

    stats: Counter[str] = Counter()
    for split_name in ds.keys():
        split_obj = ds[split_name]
        for idx, row in enumerate(_iter_elliemci_split_rows(split_obj)):
            raw_labels = _extract_row_category_labels(row, schema)
            if not raw_labels:
                stats["dropped_no_objects"] += 1
                continue

            mapped_targets: set[str] = set()
            has_disallowed = False
            normalized_originals: list[str] = []
            for raw_lbl in raw_labels:
                norm = _normalize_label_token(raw_lbl)
                normalized_originals.append(norm)
                if norm in ELLIEMCI_KEEP_MAP:
                    mapped_targets.add(ELLIEMCI_KEEP_MAP[norm])
                else:
                    has_disallowed = True
                    break

            # Gambar hanya diterima bila SEMUA objeknya memetakan ke 1 kelas yang sama.
            if has_disallowed or len(mapped_targets) != 1:
                stats["dropped_ambiguous_or_excluded"] += 1
                continue

            target_label = next(iter(mapped_targets))
            img_val = row[image_col]
            try:
                if isinstance(img_val, Image.Image):
                    saved = _add_image_record(
                        pil_img=img_val,
                        target_label=target_label,
                        source_name="elliemci/building_damages",
                        source_split=str(split_name),
                        original_label=",".join(sorted(set(normalized_originals))),
                        dest_dir=dataset_dir / target_label,
                        file_stem=f"elliemci_{split_name}_{idx:06d}",
                        deduper=deduper,
                        manifest=manifest,
                    )
                else:
                    with Image.open(img_val) as opened:
                        saved = _add_image_record(
                            pil_img=opened,
                            target_label=target_label,
                            source_name="elliemci/building_damages",
                            source_split=str(split_name),
                            original_label=",".join(sorted(set(normalized_originals))),
                            dest_dir=dataset_dir / target_label,
                            file_stem=f"elliemci_{split_name}_{idx:06d}",
                            deduper=deduper,
                            manifest=manifest,
                        )
            except Exception:
                saved = False

            if saved:
                stats[f"kept_{target_label}"] += 1
            else:
                stats["dropped_corrupt_or_duplicate"] += 1

    return dict(stats)


def _is_exposed_rebars_label(label: str) -> bool:
    """Mencocokkan variasi penulisan `ExposedRebars` secara deterministik."""
    token = label.strip().lower().replace(" ", "").replace("_", "").replace("-", "")
    return token == "exposedrebars"


def _collect_dacl10k(
    inspect_res: dict[str, Any],
    dataset_dir: Path,
    deduper: _GlobalPhashDeduplicator,
    manifest: list[dict[str, str]],
    *,
    cap: int = DACL10K_EXPOSED_REBARS_CAP,
    seed: int = 42,
) -> dict[str, int]:
    """Mengambil maks [cap] gambar `ExposedRebars` -> `rebar_spalling` dari dacl10k."""
    from PIL import Image

    dataset = inspect_res["dataset"]
    label_fields = inspect_res["label_fields"]
    if not label_fields:
        raise ValueError("Field label pada Voxel51/dacl10k tidak terdeteksi.")

    candidates: list[tuple[str, str]] = []
    for sample in dataset.iter_samples(progress=False):
        labels = _extract_fiftyone_sample_labels(sample, label_fields)
        if any(_is_exposed_rebars_label(lbl) for lbl in labels):
            split_tag = "validation" if "val" in sample.tags else "train"
            if "test" in sample.tags:
                split_tag = "test"
            candidates.append((sample.filepath, split_tag))

    rng = random.Random(seed)
    candidates.sort(key=lambda item: item[0])
    rng.shuffle(candidates)
    selected = candidates[:cap]

    stats: Counter[str] = Counter()
    stats["total_exposed_rebars_candidates"] = len(candidates)

    for idx, (filepath, split_tag) in enumerate(selected):
        try:
            with Image.open(filepath) as img:
                saved = _add_image_record(
                    pil_img=img,
                    target_label="rebar_spalling",
                    source_name="Voxel51/dacl10k",
                    source_split=split_tag,
                    original_label="ExposedRebars",
                    dest_dir=dataset_dir / "rebar_spalling",
                    file_stem=f"dacl10k_{split_tag}_{idx:05d}",
                    deduper=deduper,
                    manifest=manifest,
                )
        except Exception:
            saved = False
        if saved:
            stats["kept_rebar_spalling"] += 1
        else:
            stats["dropped_corrupt_or_duplicate"] += 1

    return dict(stats)


def _collect_optional_phi_net(
    phi_net_path: Path | None,
    dataset_dir: Path,
    deduper: _GlobalPhashDeduplicator,
    manifest: list[dict[str, str]],
) -> dict[str, int]:
    """Mengolah Φ-Net Task 7 secara ketat bila tersedia (tanpa Task 8 moderate diabaikan)."""
    from PIL import Image

    if phi_net_path is None or not phi_net_path.exists():
        return {}

    extract_root = phi_net_path
    if phi_net_path.is_file() and phi_net_path.suffix.lower() == ".zip":
        extract_root = dataset_dir.parent / "_phi_net_extracted"
        if not extract_root.exists():
            with zipfile.ZipFile(phi_net_path, "r") as zf:
                zf.extractall(extract_root)

    task8_shear_stems: set[str] = set()
    for p in extract_root.rglob("*"):
        if p.is_file() and p.suffix.lower() in IMAGE_EXTS:
            parts_lower = [part.lower() for part in p.parts]
            if any("task8" in part or "task_8" in part for part in parts_lower) and any(
                "shear" in part for part in parts_lower
            ):
                task8_shear_stems.add(p.stem.lower())

    stats: Counter[str] = Counter()
    idx = 0
    for p in sorted(extract_root.rglob("*")):
        if not p.is_file() or p.suffix.lower() not in IMAGE_EXTS:
            continue
        parts_lower = [part.lower() for part in p.parts]
        if any("task8" in part or "task_8" in part for part in parts_lower):
            continue

        parent_norm = p.parent.name.strip().lower()
        target_label: str | None = None
        if parent_norm in {"undamaged", "minor"}:
            target_label = "minor"
        elif parent_norm == "moderate":
            if p.stem.lower() in task8_shear_stems:
                target_label = "shear_crack"
            else:
                stats["dropped_moderate_without_task8_shear"] += 1
                continue
        else:
            stats["dropped_heavy_or_other"] += 1
            continue

        split_tag = "train"
        if any(s in parts_lower for s in ("val", "valid", "validation")):
            split_tag = "val"
        elif "test" in parts_lower:
            split_tag = "test"

        try:
            with Image.open(p) as img:
                saved = _add_image_record(
                    pil_img=img,
                    target_label=target_label,
                    source_name="phi_net_task7",
                    source_split=split_tag,
                    original_label=parent_norm,
                    dest_dir=dataset_dir / target_label,
                    file_stem=f"phinet_{idx:05d}",
                    deduper=deduper,
                    manifest=manifest,
                )
        except Exception:
            saved = False
        idx += 1
        if saved:
            stats[f"kept_{target_label}"] += 1
        else:
            stats["dropped_corrupt_or_duplicate"] += 1

    return dict(stats)


def _collect_not_building_sources(
    cache_dir: Path,
    dataset_dir: Path,
    deduper: _GlobalPhashDeduplicator,
    manifest: list[dict[str, str]],
    *,
    my_photos_dir: Path | None = None,
    dtd_cap: int = DTD_NOT_BUILDING_CAP,
    seed: int = 42,
) -> tuple[dict[str, int], dict[str, str]]:
    """Mengumpulkan sumber `not_building` secara resilient per sumber."""
    import numpy as np
    from PIL import Image
    from sklearn.datasets import fetch_lfw_people
    from torchvision import datasets as tv_datasets

    rng = random.Random(seed)
    stats: Counter[str] = Counter()
    failed_sources: dict[str, str] = {}
    dest = dataset_dir / "not_building"
    cache_dir.mkdir(parents=True, exist_ok=True)

    # 1. DTD (buang 7 kelas tekstur mirip retak/lubang, dibatasi dtd_cap merata per split)
    if dtd_cap > 0:
        try:
            dtd_splits = ("train", "val", "test")
            for s_idx, split_name in enumerate(dtd_splits):
                split_quota = (dtd_cap // len(dtd_splits)) + (
                    1 if s_idx < (dtd_cap % len(dtd_splits)) else 0
                )
                if split_quota <= 0:
                    continue
                dtd = tv_datasets.DTD(root=str(cache_dir), split=split_name, download=True)
                idx_to_cls = {v: k for k, v in dtd.class_to_idx.items()}
                indices = list(range(len(dtd)))
                rng.shuffle(indices)
                kept_in_split = 0
                for i in indices:
                    if kept_in_split >= split_quota:
                        break
                    pil_img, label_idx = dtd[i]
                    cls_name = idx_to_cls.get(int(label_idx), "").lower()
                    if cls_name in DTD_EXCLUDED_CLASSES:
                        stats["dtd_excluded"] += 1
                        continue
                    saved = _add_image_record(
                        pil_img=pil_img,
                        target_label="not_building",
                        source_name="torchvision_dtd",
                        source_split=split_name,
                        original_label=cls_name,
                        dest_dir=dest,
                        file_stem=f"dtd_{split_name}_{i:05d}",
                        deduper=deduper,
                        manifest=manifest,
                    )
                    if saved:
                        stats["torchvision_dtd"] += 1
                        kept_in_split += 1
        except Exception as exc:
            failed_sources["torchvision_dtd"] = str(exc)
            print(f"Peringatan: torchvision DTD gagal dimuat ({exc})")

    # 2. Flowers102
    try:
        flowers_train = tv_datasets.Flowers102(root=str(cache_dir), split="train", download=True)
        flowers_val = tv_datasets.Flowers102(root=str(cache_dir), split="val", download=True)
        for split_name, ds_part, max_take in (
            ("train", flowers_train, 250),
            ("val", flowers_val, 80),
        ):
            indices = list(range(len(ds_part)))
            rng.shuffle(indices)
            for i in indices[:max_take]:
                pil_img, cls_idx = ds_part[i]
                saved = _add_image_record(
                    pil_img=pil_img,
                    target_label="not_building",
                    source_name="torchvision_flowers102",
                    source_split=split_name,
                    original_label=f"flower_{cls_idx}",
                    dest_dir=dest,
                    file_stem=f"flowers_{split_name}_{i:05d}",
                    deduper=deduper,
                    manifest=manifest,
                )
                if saved:
                    stats["torchvision_flowers102"] += 1
    except Exception as exc:
        failed_sources["torchvision_flowers102"] = str(exc)
        print(f"Peringatan: torchvision Flowers102 gagal dimuat ({exc})")

    # 3. OxfordIIITPet (~200 sampel)
    try:
        pets = tv_datasets.OxfordIIITPet(root=str(cache_dir), split="trainval", download=True)
        pet_indices = list(range(len(pets)))
        rng.shuffle(pet_indices)
        for rank, i in enumerate(pet_indices[:200]):
            pil_img, cls_idx = pets[i]
            split_name = "val" if rank < 40 else "train"
            saved = _add_image_record(
                pil_img=pil_img,
                target_label="not_building",
                source_name="torchvision_oxford_iiit_pet",
                source_split=split_name,
                original_label=f"pet_{cls_idx}",
                dest_dir=dest,
                file_stem=f"pets_{i:05d}",
                deduper=deduper,
                manifest=manifest,
            )
            if saved:
                stats["torchvision_oxford_iiit_pet"] += 1
    except Exception as exc:
        failed_sources["torchvision_oxford_iiit_pet"] = str(exc)
        print(f"Peringatan: torchvision OxfordIIITPet gagal dimuat ({exc})")

    # 4. STL10 (~200 sampel)
    try:
        stl = tv_datasets.STL10(root=str(cache_dir), split="train", download=True)
        stl_indices = list(range(len(stl)))
        rng.shuffle(stl_indices)
        for rank, i in enumerate(stl_indices[:200]):
            pil_img, cls_idx = stl[i]
            split_name = "val" if rank < 40 else "train"
            saved = _add_image_record(
                pil_img=pil_img,
                target_label="not_building",
                source_name="torchvision_stl10",
                source_split=split_name,
                original_label=f"stl_{cls_idx}",
                dest_dir=dest,
                file_stem=f"stl_{i:05d}",
                deduper=deduper,
                manifest=manifest,
            )
            if saved:
                stats["torchvision_stl10"] += 1
    except Exception as exc:
        failed_sources["torchvision_stl10"] = str(exc)
        print(f"Peringatan: torchvision STL10 gagal dimuat ({exc})")

    # 5. sklearn LFW (~150 sampel wajah)
    try:
        lfw = fetch_lfw_people(
            data_home=str(cache_dir / "sklearn_lfw"),
            color=True,
            resize=1.0,
            min_faces_per_person=1,
            download_if_missing=True,
        )
        lfw_indices = list(range(len(lfw.images)))
        rng.shuffle(lfw_indices)
        for rank, i in enumerate(lfw_indices[:150]):
            arr = lfw.images[i]
            if arr.max() <= 1.0:
                arr = (arr * 255.0).clip(0, 255)
            pil_img = Image.fromarray(arr.astype(np.uint8))
            split_name = "val" if rank < 30 else "train"
            saved = _add_image_record(
                pil_img=pil_img,
                target_label="not_building",
                source_name="sklearn_lfw",
                source_split=split_name,
                original_label="face",
                dest_dir=dest,
                file_stem=f"lfw_{i:05d}",
                deduper=deduper,
                manifest=manifest,
            )
            if saved:
                stats["sklearn_lfw"] += 1
    except Exception as exc:
        failed_sources["sklearn_lfw"] = str(exc)
        print(f"Peringatan: sklearn LFW gagal dimuat ({exc})")

    # 6. my_photos/not_building (jika ada di Google Drive)
    if my_photos_dir is not None:
        nb_local = my_photos_dir / "not_building"
        if nb_local.is_dir():
            local_files = sorted(
                p
                for p in nb_local.rglob("*")
                if p.is_file() and p.suffix.lower() in IMAGE_EXTS
            )
            for idx, p in enumerate(local_files):
                try:
                    with Image.open(p) as img:
                        saved = _add_image_record(
                            pil_img=img,
                            target_label="not_building",
                            source_name="my_photos",
                            source_split="train",
                            original_label="local_not_building",
                            dest_dir=dest,
                            file_stem=f"my_not_building_{idx:05d}",
                            deduper=deduper,
                            manifest=manifest,
                        )
                except Exception:
                    saved = False
                if saved:
                    stats["my_photos_not_building"] += 1

    return dict(stats), failed_sources


def check_minimum_class_counts(counts: dict[str, int]) -> dict[str, Any]:
    """Memeriksa apakah kelas kerusakan mencapai batas minimum 300 gambar.

    Jika `shear_crack < 300` atau `rebar_spalling < 300`, mengembalikan status
    `below_threshold=True` beserta usulan fallback 3 kelas (`minor / damaged /
    not_building`) tanpa memodifikasi data secara sepihak.
    """
    low_classes = {
        cls_name: counts.get(cls_name, 0)
        for cls_name in DAMAGE_CLASSES
        if counts.get(cls_name, 0) < MIN_DAMAGE_SAMPLES
    }
    if not low_classes:
        return {"below_threshold": False, "low_classes": {}, "proposal": None}

    minor_count = counts.get("minor", 0)
    damaged_count = counts.get("shear_crack", 0) + counts.get("rebar_spalling", 0)
    not_building_count = counts.get("not_building", 0)
    proposal = (
        "PERINGATAN JUMLAH DATA KURANG DARI 300 GAMBAR!\n"
        f"Kelas di bawah ambang {MIN_DAMAGE_SAMPLES}: {low_classes}.\n"
        "Sesuai aturan proyek, proses dihentikan agar tidak memaksakan kelas langka.\n"
        "Usulan fallback 3 kelas (menunggu persetujuan Anda, data belum diubah):\n"
        f"  - minor        : {minor_count} gambar\n"
        f"  - damaged      : {damaged_count} gambar (gabungan shear_crack + rebar_spalling)\n"
        f"  - not_building : {not_building_count} gambar\n"
        "Alternatif lain: tambahkan dataset Φ-Net / foto lapangan ke kelas yang kurang."
    )
    return {
        "below_threshold": True,
        "low_classes": low_classes,
        "proposal": proposal,
    }


def _collect_local_damage_test_set(
    my_photos_dir: Path | None,
    local_test_dir: Path,
    deduper: _GlobalPhashDeduplicator,
    manifest: list[dict[str, str]],
) -> dict[str, int]:
    """Menyalin `my_photos/{minor,shear_crack,rebar_spalling}` ke `local_test` terpisah."""
    from PIL import Image

    counts: Counter[str] = Counter()
    if my_photos_dir is None or not my_photos_dir.exists():
        return {}

    for cls_name in ("minor", "shear_crack", "rebar_spalling"):
        src_dir = my_photos_dir / cls_name
        if not src_dir.is_dir():
            continue
        files = sorted(
            p
            for p in src_dir.rglob("*")
            if p.is_file() and p.suffix.lower() in IMAGE_EXTS
        )
        for idx, p in enumerate(files):
            try:
                with Image.open(p) as img:
                    saved = _add_image_record(
                        pil_img=img,
                        target_label=cls_name,
                        source_name="my_photos",
                        source_split="local_test",
                        original_label=f"local_{cls_name}",
                        dest_dir=local_test_dir / cls_name,
                        file_stem=f"local_{cls_name}_{idx:05d}",
                        deduper=deduper,
                        manifest=manifest,
                    )
            except Exception:
                saved = False
            if saved:
                counts[cls_name] += 1
    return dict(counts)


def build_source_aware_splits(
    manifest: list[dict[str, str]],
    splits_dir: Path,
    *,
    fallback_val_ratio: float = 0.2,
    fallback_test_ratio: float = 0.1,
) -> dict[str, dict[str, int]]:
    """Memisahkan `train`, `val`, dan `test` PER SUMBER untuk mencegah data leakage."""
    for split_name in ("train", "val", "test"):
        for cls_name in CLASSES:
            (splits_dir / split_name / cls_name).mkdir(parents=True, exist_ok=True)

    by_source_label: dict[tuple[str, str], list[dict[str, str]]] = defaultdict(list)
    for row in manifest:
        if row["source_split"] == "local_test":
            continue
        by_source_label[(row["source"], row["label"])].append(row)

    split_summary: dict[str, Counter[str]] = {
        "train": Counter(),
        "val": Counter(),
        "test": Counter(),
    }

    for (_source_name, label), rows in sorted(by_source_label.items()):
        rows_sorted = sorted(rows, key=lambda r: r["filepath"])
        raw_splits = {r["source_split"].lower() for r in rows_sorted}
        has_explicit_val = any(s in {"val", "valid", "validation"} for s in raw_splits)
        has_explicit_test = "test" in raw_splits

        if has_explicit_val or has_explicit_test:
            for row in rows_sorted:
                s = row["source_split"].lower()
                if s in {"val", "valid", "validation"}:
                    dest_split = "val"
                elif s == "test":
                    dest_split = "test"
                else:
                    dest_split = "train"
                _copy_into_split(row, splits_dir, dest_split)
                split_summary[dest_split][label] += 1
        else:
            n = len(rows_sorted)
            n_test = max(1, int(round(n * fallback_test_ratio))) if n >= 10 else 0
            n_val = max(1, int(round(n * fallback_val_ratio))) if n >= 5 else 0
            if n_test + n_val >= n:
                n_test = 0
                n_val = max(0, n // 5)

            for idx, row in enumerate(rows_sorted):
                if idx < n_test:
                    dest_split = "test"
                elif idx < n_test + n_val:
                    dest_split = "val"
                else:
                    dest_split = "train"
                _copy_into_split(row, splits_dir, dest_split)
                split_summary[dest_split][label] += 1

    return {k: dict(v) for k, v in split_summary.items()}


def _copy_into_split(
    row: dict[str, str],
    splits_dir: Path,
    dest_split: str,
) -> None:
    """Menyalin satu berkas gambar ke direktori split tujuannya."""
    src = Path(row["filepath"])
    dst = splits_dir / dest_split / row["label"] / src.name
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(src, dst)


def write_licenses_md(
    output_path: Path,
    manifest: list[dict[str, str]],
) -> None:
    """Menulis `LICENSES.md` berisi nama dataset, URL, lisensi, dan jumlah gambar."""
    per_source: Counter[str] = Counter()
    per_source_class: dict[str, Counter[str]] = defaultdict(Counter)
    for row in manifest:
        per_source[row["source"]] += 1
        per_source_class[row["source"]][row["label"]] += 1

    lines = [
        "# Lisensi & Atribusi Dataset SIGAP-Vision",
        "",
        "Daftar sumber data aktual yang dipakai dalam pembangunan dataset SIGAP-Vision:",
        "",
        "| Sumber Data | URL | Lisensi | Jumlah Gambar Dipakai | Rincian Kelas |",
        "|---|---|---|---|---|",
    ]
    for source_name, total in sorted(per_source.items()):
        meta = DEFAULT_SOURCE_META.get(
            source_name,
            {"url": "-", "license": "Lihat dokumentasi sumber"},
        )
        cls_detail = ", ".join(
            f"{cls}: {cnt}"
            for cls, cnt in sorted(per_source_class[source_name].items())
        )
        lines.append(
            f"| `{source_name}` | {meta['url']} | {meta['license']} | {total} | {cls_detail} |"
        )

    lines.extend(
        [
            "",
            "Catatan:",
            "- Seluruh gambar diproses sebagai thumbnail sisi terpanjang <= 512 px (JPEG kualitas 92, tanpa center-crop).",
            "- Foto lokal pengguna di `my_photos/{minor,shear_crack,rebar_spalling}` hanya dipakai untuk evaluasi (`local_test`), tidak pernah masuk training.",
        ]
    )
    output_path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def build_dataset_pipeline(
    *,
    work_dir: Path,
    elliemci_inspect: dict[str, Any],
    dacl10k_inspect: dict[str, Any],
    phi_net_path: Path | None = None,
    my_photos_dir: Path | None = None,
    dacl10k_cap: int = DACL10K_EXPOSED_REBARS_CAP,
    dtd_cap: int = DTD_NOT_BUILDING_CAP,
    seed: int = 42,
) -> dict[str, Any]:
    """Menjalankan penyusunan dataset, dedupe global, pengecekan batas 300, & split."""
    dataset_dir = work_dir / "dataset"
    splits_dir = work_dir / "splits"
    cache_dir = work_dir / "cache"
    for d in (dataset_dir, splits_dir):
        if d.exists():
            shutil.rmtree(d)
        d.mkdir(parents=True, exist_ok=True)
    for cls_name in CLASSES:
        (dataset_dir / cls_name).mkdir(parents=True, exist_ok=True)

    deduper = _GlobalPhashDeduplicator()
    manifest: list[dict[str, str]] = []

    elliemci_stats = _collect_elliemci(elliemci_inspect, dataset_dir, deduper, manifest)
    dacl_stats = _collect_dacl10k(
        dacl10k_inspect,
        dataset_dir,
        deduper,
        manifest,
        cap=dacl10k_cap,
        seed=seed,
    )
    phi_stats = _collect_optional_phi_net(phi_net_path, dataset_dir, deduper, manifest)
    nb_stats, nb_failed_sources = _collect_not_building_sources(
        cache_dir,
        dataset_dir,
        deduper,
        manifest,
        my_photos_dir=my_photos_dir,
        dtd_cap=dtd_cap,
        seed=seed,
    )
    local_test_stats = _collect_local_damage_test_set(
        my_photos_dir,
        splits_dir / "local_test",
        deduper,
        manifest,
    )

    train_pool_counts: Counter[str] = Counter()
    per_class_per_source: dict[str, dict[str, int]] = {
        cls_name: {} for cls_name in CLASSES
    }
    for row in manifest:
        if row["source_split"] == "local_test":
            continue
        train_pool_counts[row["label"]] += 1
        src_map = per_class_per_source[row["label"]]
        src_map[row["source"]] = src_map.get(row["source"], 0) + 1

    manifest_csv = work_dir / "dataset_manifest.csv"
    with manifest_csv.open("w", newline="", encoding="utf-8") as fh:
        writer = csv.DictWriter(
            fh,
            fieldnames=[
                "filepath",
                "label",
                "source",
                "source_split",
                "original_label",
                "phash",
            ],
        )
        writer.writeheader()
        writer.writerows(manifest)

    write_licenses_md(work_dir / "LICENSES.md", manifest)

    min_check = check_minimum_class_counts(dict(train_pool_counts))
    split_summary: dict[str, dict[str, int]] = {}
    if not min_check["below_threshold"]:
        split_summary = build_source_aware_splits(manifest, splits_dir)

    summary = {
        "train_pool_counts": {c: train_pool_counts.get(c, 0) for c in CLASSES},
        "per_class_per_source": per_class_per_source,
        "local_test_counts": local_test_stats,
        "duplicates_dropped": deduper.duplicates_dropped,
        "elliemci_stats": elliemci_stats,
        "dacl10k_stats": dacl_stats,
        "phi_net_stats": phi_stats,
        "not_building_stats": nb_stats,
        "failed_sources": nb_failed_sources,
        "min_check": min_check,
        "split_summary": split_summary,
        "manifest_csv": str(manifest_csv),
        "licenses_md": str(work_dir / "LICENSES.md"),
    }
    (work_dir / "dataset_summary.json").write_text(
        json.dumps(summary, indent=2, ensure_ascii=False) + "\n",
        encoding="utf-8",
    )
    return summary

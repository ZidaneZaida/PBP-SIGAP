# Direktori Aset Model SIGAP-Vision

Status: **Terpasang (`sigap_vision_v1.tflite` — varian `float16`, siap pakai 100% offline)**

## Berkas Aktif di Direktori Ini
- `sigap_vision_v1.tflite` — Model **MobileNetV3Small (`float16` quantization)** berukuran **1.86 MB** (1.951.548 byte), input `224x224x3` (`float32`), normalisasi `minus1_1` (`[-1, 1]`).
- `sigap_vision_labels.txt` — Urutan 4 kelas target: `minor`, `shear_crack`, `rebar_spalling`, `not_building`.
- `sigap_vision_metadata.json` — Konfigurasi preprocessing dan kalibrasi ambang (`confidence_threshold: 0.65`, `damage_alert_threshold: 0.5`, `margin_threshold: 0.12`, `not_building_threshold: 0.45`).

## Ringkasan Evaluasi Model Terpasang (`float16`)
Sumber laporan lengkap: `ml/sigap_vision/TRAINING_REPORT.md` dan atribusi dataset di `ml/sigap_vision/LICENSES.md`.

- **Akurasi Test Split (`test_source`, 308 sampel):** `86.36%` (Macro F1: `0.8675`)
- **Akurasi Validation (`val`, 644 sampel):** `91.15%` (Macro F1: `0.9004`)
- **Recall `rebar_spalling`:** `100%` (test & val), dengan **0** kesalahan `rebar_spalling` diprediksi sebagai `minor`.
- **Recall `shear_crack`:** `82.19%` (test) / `88.32%` (val).
- **Latensi rata-rata inferensi TFLite:** `3.36 ms/gambar`.

> **Mengapa varian `int8` tidak dipakai?**  
> Hasil benchmark pada `TRAINING_REPORT.md` menunjukkan `sigap_vision_v1_int8.tflite` mengalami penurunan akurasi menjadi `63.31%` dan recall `rebar_spalling` jatuh ke `28%`, sehingga varian `float16` dipilih demi keselamatan triase.

## Batasan Produk
Hasil `minor` berarti **tidak terlihat tanda kerusakan serius pada foto ini**, bukan jaminan bahwa bangunan aman. Fitur ini adalah triase visual awal on-device dan bukan pengganti penilaian insinyur struktur atau petugas BPBD.

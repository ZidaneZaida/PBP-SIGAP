# Pipeline Dataset & Training SIGAP-Vision (4 Kelas Pola Visual)

Direktori ini berisi skrip dan notebook Google Colab (GPU T4) untuk menyusun dataset, melatih `MobileNetV3Small`, mengkalibrasi threshold, dan mengekspor model TFLite (`float16` dan `int8`) untuk aplikasi Flutter **SIGAP-Vision**.

## 1. Skema 4 Kelas Berbasis Pola Visual

| Indeks | Kelas | Definisi Visual |
|---|---|---|
| `0` | `minor` | Bangunan/dinding utuh atau retak rambut non-struktural pada plester/cat |
| `1` | `shear_crack` | Retak geser diagonal / X pada dinding bata atau kolom/balok |
| `2` | `rebar_spalling` | Beton terkelupas dengan tulangan besi terlihat |
| `3` | `not_building` | Objek bukan bangunan (foto wajah, meja, kendaraan, teks, bunga, hewan, tekstur) |

> **Batasan Produk:** Hasil `minor` berarti *"tidak terlihat tanda serius di foto ini"*, bukan jaminan aman. Aplikasi bukan pengganti penilaian insinyur struktur.

## 2. Sumber Data Resmi Pipeline

1. **HF `elliemci/building_damages`** (CC BY 4.0, gated — butuh token HF): `undamage` → `minor`, `shear` → `shear_crack`; hanya gambar yang seluruh objeknya memetakan ke kelas yang sama.
2. **HF `Voxel51/dacl10k`** via `fiftyone` (CC BY 4.0): hanya `ExposedRebars` → `rebar_spalling` (maksimal 250 gambar agar tidak bias jembatan).
3. **(Opsional) Φ-Net Task 7** di Google Drive (hanya bila zip sudah diunggah).
4. **`not_building`**: torchvision `DTD` (membuang 7 tekstur retak/lubang), `Flowers102`, `OxfordIIITPet` (~200), `STL10` (~200), sklearn `LFW` (~150), serta `my_photos/not_building` di Drive.
5. **Test Set Lokal:** foto HP di `my_photos/{minor,shear_crack,rebar_spalling}` tidak pernah dimasukkan ke training (`local_test` terpisah).

## 2. Catatan Kompatibilitas Google Colab (Python 3.13)

- Notebook menggunakan `"datasets>=3.0,<4.0"` + loader 3 lapis pada `dataset_builder.py` (`refs/convert/parquet` → `load_dataset` → `snapshot_download` COCO fallback) agar dataset `elliemci/building_damages` tidak gagal karena `Dataset scripts are no longer supported`.
- Jangan menimpa `tensorflow`, `torchvision`, `scikit-learn`, `pillow`, atau `matplotlib` bawaan Colab agar tetap cocok dengan CUDA T4 dan Python 3.13.
- Token Hugging Face (`HF_TOKEN`) bisa diisi lewat popup `getpass` atau disimpan di menu **Secrets 🔑** Colab dengan nama `HF_TOKEN`.

## 3. Aturan Kualitas & Anti-Leakage

- Thumbnail disimpan dengan sisi terpanjang `<= 512 px`, JPEG kualitas `92`, **tanpa center-crop**.
- Deduplikasi global berbasis *perceptual hash* (`imagehash.phash`).
- Split `train / val / test` dilakukan **per sumber** (bukan acak campur lintas sumber).
- Jika `shear_crack` atau `rebar_spalling` `< 300` gambar, pipeline berhenti dan mengusulkan fallback 3 kelas (`minor / damaged / not_building`).

## 4. Pemasangan ke Aplikasi Flutter

Setelah mengunduh `sigap_vision_bundle.zip` dari Colab:

1. Bandingkan metrik `sigap_vision_v1_float16.tflite` vs `sigap_vision_v1_int8.tflite` di `TRAINING_REPORT.md` (utamakan recall `rebar_spalling` & `shear_crack`, serta ukuran `< 8 MB`).
2. Salin salah satu berkas `.tflite` terpilih ke `app/assets/models/sigap_vision_v1.tflite`.
3. Salin `sigap_vision_labels.txt` dan `sigap_vision_metadata.json` ke `app/assets/models/`.
4. Bangun ulang aplikasi dari `app/`:

```bash
flutter pub get
flutter build apk --release
```

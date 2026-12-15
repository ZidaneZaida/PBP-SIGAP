# Laporan Training & Evaluasi Model SIGAP-Vision

- **Tanggal ekspor (UTC):** 2026-12-15T06:41:20.283398+00:00
- **Arsitektur:** MobileNetV3Small (`weights='imagenet'`, input `224x224x3`, normalisasi `[-1, 1]`)
- **Kelas target (4):** minor, shear_crack, rebar_spalling, not_building

## 1. Jumlah Data per Split & Kelas
- **train:** {'minor': 447, 'shear_crack': 485, 'rebar_spalling': 348, 'not_building': 798}
- **val:** {'minor': 138, 'shear_crack': 137, 'rebar_spalling': 100, 'not_building': 269}
- **test:** {'minor': 73, 'shear_crack': 73, 'rebar_spalling': 50, 'not_building': 112}

### Rincian per Kelas & Sumber
- **`minor`:** {'elliemci/building_damages (test)': 73, 'elliemci/building_damages (train)': 447, 'elliemci/building_damages (validation)': 138}
- **`shear_crack`:** {'elliemci/building_damages (test)': 73, 'elliemci/building_damages (train)': 485, 'elliemci/building_damages (validation)': 137}
- **`rebar_spalling`:** {'Voxel51/dacl10k (train)': 498}
- **`not_building`:** {'torchvision_flowers102 (train)': 250, 'torchvision_flowers102 (val)': 80, 'torchvision_oxford_iiit_pet (val)': 40, 'torchvision_oxford_iiit_pet (train)': 160, 'torchvision_stl10 (val)': 40, 'torchvision_stl10 (train)': 159, 'sklearn_lfw (val)': 30, 'sklearn_lfw (train)': 120, 'torchvision_dtd (train)': 109, 'torchvision_dtd (val)': 79, 'torchvision_dtd (test)': 112}

## 2. Metrik Evaluasi Validation
- Total sampel: **644**
- Accuracy: **0.9115** | Macro F1: **0.9004**
- Kesalahan berbahaya (kerusakan dianggap `minor`): `{'rebar_spalling_predicted_as_minor': 0, 'shear_crack_predicted_as_minor': 16}`

| Kelas | Precision | Recall | F1 | Support |
|---|---|---|---|---|
| `minor` | 0.8359 | 0.7754 | 0.8045 | 138 |
| `shear_crack` | 0.7961 | 0.8832 | 0.8374 | 137 |
| `rebar_spalling` | 0.9615 | 1.0000 | 0.9804 | 100 |
| `not_building` | 0.9962 | 0.9628 | 0.9792 | 269 |

## 3. Metrik Evaluasi Test Split Sumber
- Total sampel: **308**
- Accuracy: **0.8636** | Macro F1: **0.8675**
- Kesalahan berbahaya (kerusakan dianggap `minor`): `{'rebar_spalling_predicted_as_minor': 0, 'shear_crack_predicted_as_minor': 11}`

| Kelas | Precision | Recall | F1 | Support |
|---|---|---|---|---|
| `minor` | 0.7093 | 0.8356 | 0.7673 | 73 |
| `shear_crack` | 0.8333 | 0.8219 | 0.8276 | 73 |
| `rebar_spalling` | 0.9259 | 1.0000 | 0.9615 | 50 |
| `not_building` | 0.9896 | 0.8482 | 0.9135 | 112 |

## 5. Kalibrasi Ambang Confidence
- Ambang tidak yakin (`confidence_threshold`): **`0.65`**
- Ambang waspada kelas kerusakan (`damage_alert_threshold`): **`0.5`**
- Ambang margin (`margin_threshold`): **`0.12`**

## 6. Perbandingan TFLite float16 vs int8

| Varian | Ukuran (MB) | Input/Output Dtype | Accuracy | Recall `rebar_spalling` | Recall `shear_crack` | Latensi (ms/img) |
|---|---|---|---|---|---|---|
| `sigap_vision_v1_float16.tflite` | 1.861 | <class 'numpy.float32'> / <class 'numpy.float32'> | 0.8636 | 1.0 | 0.8219 | 3.36 |
| `sigap_vision_v1_int8.tflite` | 1.185 | <class 'numpy.int8'> / <class 'numpy.int8'> | 0.6331 | 0.28 | 0.4247 | 8.65 |

### Uji Inferensi TFLite pada 10 Gambar

| Berkas | Kelas Asli | Pred float16 (Skor) | Pred int8 (Skor) |
|---|---|---|---|
| `elliemci_test_000003.jpg` | `minor` | `minor` (0.985) | `minor` (0.473) |
| `elliemci_test_000028.jpg` | `minor` | `minor` (0.981) | `minor` (0.832) |
| `elliemci_test_000032.jpg` | `minor` | `minor` (0.654) | `minor` (0.621) |
| `elliemci_test_000008.jpg` | `shear_crack` | `shear_crack` (0.916) | `not_building` (0.680) |
| `elliemci_test_000014.jpg` | `shear_crack` | `minor` (0.544) | `not_building` (0.426) |
| `elliemci_test_000025.jpg` | `shear_crack` | `shear_crack` (0.900) | `minor` (0.645) |
| `dacl10k_train_00000.jpg` | `rebar_spalling` | `rebar_spalling` (1.000) | `rebar_spalling` (0.820) |
| `dacl10k_train_00001.jpg` | `rebar_spalling` | `rebar_spalling` (0.998) | `not_building` (0.703) |
| `dacl10k_train_00002.jpg` | `rebar_spalling` | `rebar_spalling` (0.964) | `not_building` (0.949) |
| `dtd_test_00093.jpg` | `not_building` | `not_building` (0.995) | `not_building` (0.996) |

## 7. Keterbatasan & Risiko Domain Shift
- **Dominasi data luar negeri & jembatan:** sumber `elliemci/building_damages` dan `Voxel51/dacl10k` didominasi bangunan beton/jembatan dari luar negeri, berbeda material dengan rumah bata merah berplester tipikal di Kota Padang/Indonesia.
- **Ketergantungan sudut & pencahayaan:** foto gelap, jarak terlalu jauh, atau tertutup puing dapat menurunkan recall retak geser halus.
- **Skop triase visual:** model hanya menilai pola permukaan yang tampak pada foto, bukan kondisi pondasi atau kekuatan tulangan tersembunyi.

## 8. Batasan Produk (Wajib)
> Hasil "minor" berarti "tidak terlihat tanda serius di foto ini", bukan jaminan aman. Aplikasi bukan pengganti penilaian insinyur struktur.

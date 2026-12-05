# Modul Suar SOS Darurat (FE-09)

Mode darurat **tanpa internet** untuk korban terjebak reruntuhan pasca-gempa.
Tiga saluran bantuan berjalan 100% di perangkat.

## Struktur

```
app/lib/features/emergency/
├── domain/beacon_models.dart                Capability, ActionResult, MorsePattern, konfigurasi
├── data/beacon_device.dart                  Implementasi plugin (BLE, audio, torch)
└── presentation/
    ├── emergency_beacon_controller.dart     State machine + MorseStrobeDriver
    └── screens/emergency_beacon_screen.dart UI gelap hemat baterai
```

## Saluran bantuan

| Saluran | Teknologi | Catatan |
|---|---|---|
| Suar BLE | `flutter_ble_peripheral` | Memancarkan nama `SIGAP-SOS` + UUID layanan kustom |
| Sirene | `audioplayers` | Nada 2.8 kHz, WAV dibangkitkan di runtime, loop |
| Strobo Morse | `torch_light` | Pola `... --- ...`, titik 220 ms / garis 660 ms |

## Prinsip keamanan & privasi

- **Tanpa jaringan**: tidak ada request API, tidak ada data yang dikirim.
- **Tanpa persistensi**: koordinat hanya ditahan di memori layar.
- **UUID kustom**: `7a3f1e10-9b2c-4d51-8f0a-6c5e2b9d1a44`, bukan layanan standar
  Bluetooth SIG, sehingga tidak tertukar dengan perangkat lain.
- **Least privilege**: `RECORD_AUDIO` dan `WRITE_EXTERNAL_STORAGE` yang dibawa
  plugin kamera dihapus lewat `tools:node="remove"`.
- **Fail safe**: `stopAll()` dan `dispose()` selalu mematikan BLE/sirene, bahkan
  ketika plugin melempar galat.

## Platform

| Platform | Status | Catatan |
|---|---|---|
| Android | ✅ | `BLUETOOTH_ADVERTISE` (API 31+) & `BLUETOOTH` (≤ API 30), `WAKE_LOCK` |
| iOS | ⚙️ Izin siap | `NSBluetoothAlwaysUsageDescription`, `bluetooth-peripheral` background mode; belum diuji di perangkat |
| Web/Linux/macOS/Windows | ❌ | BLE advertising tidak tersedia; tombol dinonaktifkan |

## Pengujian

```bash
cd app
flutter test test/fe09_emergency_beacon_test.dart        # controller + Morse
flutter test test/fe09_emergency_beacon_screen_test.dart # widget + dispose
flutter build apk --debug                                # verifikasi manifest
```

Cek manifest gabungan setelah build:

```bash
grep -oE 'android:name="android.permission.[A-Z_]+"' \
  build/app/intermediates/merged_manifests/debug/processDebugManifest/AndroidManifest.xml
```

Pastikan `RECORD_AUDIO` dan `WRITE_EXTERNAL_STORAGE` **tidak** muncul.

## Sisa pekerjaan

- **Background service (NFR-BLE-02)**: BLE saat ini berhenti ketika proses
  aplikasi dimatikan sistem. Diperlukan `flutter_foreground_task` untuk menjaga
  pemancaran saat layar terkunci.
- **QA-01**: uji mode pesawat di perangkat fisik dengan BLE (butuh dua perangkat).
- **iOS**: perlu `UIBackgroundModes` diuji di perangkat nyata.

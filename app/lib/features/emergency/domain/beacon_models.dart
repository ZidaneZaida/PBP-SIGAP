/// Model & kontrak modul Suar SOS Darurat (FE-09).
///
/// Modul ini bekerja **tanpa internet**: BLE advertising, sirene akustik, dan
/// strobo Morse dijalankan sepenuhnya di perangkat. Tidak ada data yang dikirim
/// ke server, sehingga tidak ada risiko kebocoran data pengguna dari fitur ini.
library;

/// Status dukungan perangkat untuk satu kemampuan darurat.
enum BeaconCapability {
  /// Perangkat & platform mendukung fitur ini.
  supported,

  /// Tidak didukung perangkat (mis. BLE advertising tidak tersedia).
  unsupported,

  /// Izin belum diberikan pengguna.
  permissionDenied,

  /// Izin ditolak permanen; pengguna harus membuka Pengaturan aplikasi.
  permissionPermanentlyDenied,

  /// Perangkat tidak punya perangkat keras yang dibutuhkan (mis. tidak ada LED).
  noHardware,

  /// Fitur dinyalakan/dimatikan pengguna, bukan status perangkat.
  inactive,
}

/// Hasil permintaan menyalakan/mematikan suar.
class BeaconActionResult {
  final bool ok;
  final String message;

  /// `true` bila pengguna perlu diminta membuka Pengaturan aplikasi.
  final bool needsAppSettings;

  const BeaconActionResult.success(this.message)
      : ok = true,
        needsAppSettings = false;

  const BeaconActionResult.failure(this.message, {this.needsAppSettings = false})
      : ok = false;

  @override
  String toString() => message;
}

/// Pola kedip strobo Morse yang didukung.
enum MorsePattern {
  /// `... --- ...` — sinyal darurat internasional.
  sos('SOS', '... --- ...'),

  /// Kilat lambat berulang, untuk panduan visual saat baterai menipis.
  slowFlash('Kilat Lambat', '— — —');

  const MorsePattern(this.label, this.morseCode);

  final String label;
  final String morseCode;
}

/// Hasil pengambilan koordinat terakhir untuk ditampilkan pada layar suar.
class BeaconLastLocation {
  final double latitude;
  final double longitude;

  const BeaconLastLocation(this.latitude, this.longitude);

  /// Label koordinat 5 desimal, cukup presisi untuk pencarian tim SAR
  /// (~1 meter) tanpa membocorkan lebih dari yang diperlukan.
  String get label =>
      '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}';
}

/// Konstanta modul suar darurat.
class BeaconConfig {
  const BeaconConfig._();

  /// UUID layanan darurat SIGAP yang dipancarkan lewat BLE.
  ///
  /// Basis Bluetooth SIG (`...-0000-1000-8000-00805f9b34fb`) sengaja tidak
  /// dipakai agar tidak bertabrakan dengan layanan standar.
  static const String serviceUuid = '7a3f1e10-9b2c-4d51-8f0a-6c5e2b9d1a44';

  /// Nama perangkat yang dipancarkan; dikenali tim SAR lewat daftar pemindai BLE.
  static const String localName = 'SIGAP-SOS';

  /// Interval iklan BLE (ms). 500 ms menyeimbangkan jangkauan dan daya
  /// (target NFR-BLE-03: ≤15% baterai per jam).
  static const int advertiseIntervalMs = 500;

  /// Nada sirene darurat (Hz) — di atas ambang kebisingan reruntuhan.
  static const double sirenFrequencyHz = 2800;

  /// Durasi satu siklus sirene (detik).
  static const double sirenCycleSeconds = 0.7;

  /// Interval jeda antar-siklus sirene (detik).
  static const double sirenGapSeconds = 0.35;

  /// Durasi unit Morse (milidetik): titik = 1 unit, garis = 3 unit.
  static const int morseUnitMs = 220;

  /// Aplikasi tidak pernah menjalankan mode ini tanpa persetujuan pengguna;
  /// konstanta ini hanya menandai bahwa endpoint API tidak dipakai.
  static const String? remoteEndpoint = null;
}

/// Kontrak perangkat untuk seluruh aksi suar darurat.
///
/// Diabstraksi agar layar dapat diuji tanpa plugin native, dan agar setiap
/// kegagalan platform dapat ditampilkan sebagai pesan yang jujur ke pengguna.
abstract class EmergencyBeaconDevice {
  /// Memeriksa dukungan BLE advertising pada perangkat ini.
  Future<BeaconCapability> checkBleCapability();

  /// Menyalakan iklan BLE. Melempar [BeaconException] bila gagal.
  Future<void> startBleAdvertising();

  /// Mematikan iklan BLE.
  Future<void> stopBleAdvertising();

  /// Memeriksa apakah perangkat punya lampu kilat.
  Future<BeaconCapability> checkTorchCapability();

  /// Menyalakan lampu kilat terus-menerus.
  Future<void> setTorch(bool on);

  /// Memutar sirene darurat. Implementasi wajib mengulang sampai [stopSiren].
  Future<void> startSiren();

  /// Menghentikan sirene.
  Future<void> stopSiren();

  /// Membuka Pengaturan aplikasi (untuk izin yang ditolak permanen).
  Future<bool> openAppSettings();
}

/// Galat terstruktur modul suar.
class BeaconException implements Exception {
  final String message;
  final bool needsAppSettings;

  const BeaconException(this.message, {this.needsAppSettings = false});

  @override
  String toString() => message;
}

/// Modul suar darurat sengaja tidak memanggil API apa pun.
///
/// Seluruh aksi berjalan di perangkat sehingga tetap bekerja saat jaringan
/// seluler lumpuh pascagempa.
const bool beaconUsesNetwork = false;

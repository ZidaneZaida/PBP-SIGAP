/// Flag build yang dibaca saat kompilasi (`--dart-define`), bukan saat runtime.
///
/// Dipakai untuk memisahkan build pameran dengan build yang beredar luas:
/// kontrol yang memicu peringatan palsu hanya boleh ada saat demonstrasi.
class AppFlags {
  AppFlags._();

  /// Menampilkan kontrol simulasi darurat (pill header Beranda dan tombol
  /// "Simulasikan Peringatan Darurat" di tab Peringatan).
  ///
  /// Default `false` supaya build rilis tidak pernah punya tombol yang bisa
  /// memicu kepanikan bila tersentuh tak sengaja. Aktifkan untuk pameran:
  /// `flutter build apk --dart-define=ENABLE_DEMO_CONTROLS=true`.
  static const bool enableDemoControls =
      bool.fromEnvironment('ENABLE_DEMO_CONTROLS', defaultValue: false);

  /// Label pita yang wajib terlihat selama mode darurat berasal dari simulasi.
  static const String simulationBannerText =
      'MODE SIMULASI — BUKAN PERINGATAN BMKG ASLI';
}

/// Kumpulan validator form bersama untuk autentikasi dan pengelolaan akun SIGAP.
///
/// Memastikan aturan validasi klien selaras dengan batas validasi di backend
/// (trust boundary) sehingga umpan balik langsung tampil sebelum permintaan dikirim.
class Validators {
  Validators._();

  static final RegExp _emailPattern = RegExp(
    r'^[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$',
  );

  /// Memvalidasi alamat email wajib diisi dan berformat email standar.
  static String? email(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Alamat email tidak boleh kosong';
    }
    if (!_emailPattern.hasMatch(trimmed)) {
      return 'Format email tidak valid';
    }
    return null;
  }

  /// Memvalidasi kolom teks wajib diisi (tidak kosong atau hanya spasi).
  static String? requiredField(
    String? value, {
    String fieldName = 'Kolom ini',
  }) {
    if (value == null || value.trim().isEmpty) {
      return '$fieldName tidak boleh kosong';
    }
    return null;
  }

  /// Memvalidasi kata sandi minimal 8 karakter sesuai kebijakan backend Django.
  static String? passwordMin8(String? value) {
    if (value == null || value.isEmpty) {
      return 'Kata sandi tidak boleh kosong';
    }
    if (value.length < 8) {
      return 'Kata sandi minimal 8 karakter';
    }
    return null;
  }
}


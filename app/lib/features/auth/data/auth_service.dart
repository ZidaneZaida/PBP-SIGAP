import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_config.dart';
import '../../../core/network/token_manager.dart';
import '../../../core/services/push_notification_service.dart';
import '../../vision/data/damage_report_local_store.dart';

/// Model ringkas Pengguna SIGAP
class UserModel {
  final String id;
  final String email;
  final String fullName;
  final String role;
  final String phone;
  final String photoUrl;
  final String primaryArea;

  UserModel({
    required this.id,
    required this.email,
    required this.fullName,
    required this.role,
    this.phone = '',
    this.photoUrl = '',
    this.primaryArea = 'Kota Padang',
  });

  factory UserModel.fromJson(Map<String, dynamic> json) {
    final profile = json['profile'] as Map<String, dynamic>? ?? {};
    return UserModel(
      id: json['id']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      fullName: json['full_name']?.toString() ?? 'Warga Padang',
      role: json['role']?.toString() ?? 'citizen',
      phone: profile['phone']?.toString() ?? '',
      photoUrl: profile['photo_url']?.toString() ?? '',
      primaryArea: profile['primary_area']?.toString() ?? 'Kota Padang',
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'email': email,
    'full_name': fullName,
    'role': role,
    'phone': phone,
    'photo_url': photoUrl,
    'primary_area': primaryArea,
  };
}

/// Service untuk menangani operasi autentikasi ke backend Django.
class AuthService {
  /// Penanda reaktif setiap kali cache profil pengguna lokal diperbarui.
  static final ValueNotifier<int> profileVersion = ValueNotifier<int>(0);

  final ApiClient _api;

  /// Membuat instance [AuthService]; [api] dapat disuntikkan untuk pengujian.
  AuthService({ApiClient? api}) : _api = api ?? ApiClient();

  /// Registrasi akun baru
  Future<UserModel> register({
    required String email,
    required String password,
    required String fullName,
    String? phone,
  }) async {
    final response = await _api.post(
      ApiConfig.register,
      requiresAuth: false,
      body: {
        'email': email,
        'password': password,
        'full_name': fullName,
        if (phone != null && phone.isNotEmpty) 'phone': phone,
      },
    );

    if (response is Map<String, dynamic>) {
      final user = UserModel.fromJson(response['user'] as Map<String, dynamic>);
      final tokens = response['tokens'] as Map<String, dynamic>?;
      if (tokens != null) {
        await TokenManager.saveTokens(
          access: tokens['access'].toString(),
          refresh: tokens['refresh'].toString(),
        );
      }
      await TokenManager.saveUserData(user.toJson());
      profileVersion.value++;
      return user;
    }
    throw ApiException(
      statusCode: 500,
      code: 'PARSING_ERROR',
      message: 'Format respon server tidak dikenali.',
    );
  }

  /// Login dengan email dan kata sandi
  Future<UserModel> login({
    required String email,
    required String password,
  }) async {
    final response = await _api.post(
      ApiConfig.login,
      requiresAuth: false,
      body: {
        'email': email,
        'password': password,
      },
    );

    if (response is Map<String, dynamic>) {
      final user = UserModel.fromJson(response['user'] as Map<String, dynamic>);
      final tokens = response['tokens'] as Map<String, dynamic>?;
      if (tokens != null) {
        await TokenManager.saveTokens(
          access: tokens['access'].toString(),
          refresh: tokens['refresh'].toString(),
        );
      }
      await TokenManager.saveUserData(user.toJson());
      profileVersion.value++;
      return user;
    }
    throw ApiException(
      statusCode: 500,
      code: 'PARSING_ERROR',
      message: 'Format respon login tidak dikenali.',
    );
  }

  /// Meminta pengiriman tautan pemulihan kata sandi ke [email] pengguna.
  ///
  /// Server selalu merespons sukses secara generik untuk mencegah enumerasi akun.
  Future<void> requestPasswordReset({required String email}) async {
    await _api.post(
      ApiConfig.passwordReset,
      requiresAuth: false,
      body: {'email': email.trim().toLowerCase()},
    );
  }

  /// Mengunggah foto profil ke backend dan memperbarui cache user lokal.
  ///
  /// Mengembalikan URL publik foto baru dari server.
  Future<String> uploadProfilePhoto({
    required List<int> bytes,
    required String filename,
    required String mimeType,
  }) async {
    final response = await _api.postMultipart(
      ApiConfig.uploadPhoto,
      fieldName: 'photo',
      bytes: bytes,
      filename: filename,
      mimeType: mimeType,
      requiresAuth: true,
    );
    if (response is Map<String, dynamic>) {
      final photoUrl = response['photo_url']?.toString() ?? '';
      if (photoUrl.isNotEmpty) {
        final existing = await TokenManager.getUserData();
        if (existing != null) {
          existing['photo_url'] = photoUrl;
          await TokenManager.saveUserData(existing);
        }
        profileVersion.value++;
        return photoUrl;
      }
    }
    throw ApiException(
      statusCode: 500,
      code: 'PARSING_ERROR',
      message: 'Format respon unggah foto tidak dikenali.',
    );
  }

  /// Mengambil profil terkini pengguna yang sedang login
  Future<UserModel> getProfile() async {
    final response = await _api.get(ApiConfig.me, requiresAuth: true);
    if (response is Map<String, dynamic>) {
      final user = UserModel.fromJson(response);
      await TokenManager.saveUserData(user.toJson());
      profileVersion.value++;
      return user;
    }
    throw ApiException(
      statusCode: 500,
      code: 'PARSING_ERROR',
      message: 'Gagal memuat profil pengguna.',
    );
  }

  /// Mengubah kata sandi akun yang sedang masuk dan memperbarui token sesi baru.
  ///
  /// Backend mencabut seluruh refresh token lama di perangkat lain dan
  /// mengembalikan pasangan token baru untuk perangkat aktif.
  Future<void> changePassword({
    required String oldPassword,
    required String newPassword,
  }) async {
    final response = await _api.post(
      ApiConfig.passwordChange,
      requiresAuth: true,
      body: {
        'old_password': oldPassword,
        'new_password': newPassword,
      },
    );
    if (response is Map<String, dynamic>) {
      final tokens = response['tokens'] as Map<String, dynamic>?;
      if (tokens != null &&
          tokens['access'] != null &&
          tokens['refresh'] != null) {
        await TokenManager.saveTokens(
          access: tokens['access'].toString(),
          refresh: tokens['refresh'].toString(),
        );
      }
    }
  }

  /// Menghapus akun pengguna secara permanen setelah re-autentikasi kata sandi.
  ///
  /// Membersihkan seluruh kredensial dan data lokal pengguna di perangkat ini
  /// setelah server mengonfirmasi penghapusan.
  Future<void> deleteAccount({required String password}) async {
    await _api.delete(
      ApiConfig.me,
      requiresAuth: true,
      body: {'password': password},
    );
    await TokenManager.clear();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('sigap_local_family_meeting_point');
    } catch (_) {
      // Abaikan bila SharedPreferences belum siap.
    }
    try {
      await ResilientDamageReportStore().clearAll();
    } catch (_) {
      // Abaikan bila SQLite/store lokal belum diinisialisasi.
    }
  }

  /// Logout akun dan masukkan refresh token ke blacklist backend
  Future<void> logout() async {
    try {
      // Buang token FCM lebih dulu: perangkat bekas tidak boleh tetap menerima
      // notifikasi gempa milik akun ini setelah pengguna keluar.
      await PushNotificationService().unregisterCurrentToken();
    } catch (_) {
      // Token FCM tetap dibersihkan backend lewat FCM saat token mati.
    }
    try {
      final refresh = await TokenManager.getRefreshToken();
      if (refresh != null && refresh.isNotEmpty) {
        await _api.post(
          ApiConfig.logout,
          requiresAuth: true,
          body: {'refresh': refresh},
        );
      }
    } catch (_) {
      // Abaikan error saat logout agar user tetap bisa keluar dari aplikasi lokal
    } finally {
      await TokenManager.clear();
    }
  }
}


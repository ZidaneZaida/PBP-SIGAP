import 'package:flutter/foundation.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_config.dart';

/// Satu kejadian/peringatan bencana dari `GET /api/alerts/`.
class AlertItem {
  final String id;
  final String disasterType;
  final String title;
  final String? severity;
  final String status;
  final String affectedArea;
  final double? magnitude;
  final int? depthKm;
  final String? sourceName;
  final DateTime? publishedAt;
  final DateTime? expiresAt;

  const AlertItem({
    required this.id,
    required this.disasterType,
    required this.title,
    required this.status,
    required this.affectedArea,
    this.severity,
    this.magnitude,
    this.depthKm,
    this.sourceName,
    this.publishedAt,
    this.expiresAt,
  });

  /// Membaca satu item alert; mengembalikan null bila `id`/`title` tidak ada.
  static AlertItem? fromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString() ?? '';
    final title = json['title']?.toString() ?? '';
    if (id.isEmpty || title.isEmpty) return null;

    final source = json['source'];
    return AlertItem(
      id: id,
      disasterType: json['disaster_type']?.toString() ?? 'earthquake',
      title: title,
      severity: json['severity']?.toString(),
      status: json['status']?.toString() ?? 'active',
      affectedArea: json['affected_area']?.toString() ?? 'Kota Padang',
      magnitude: (json['magnitude'] as num?)?.toDouble(),
      depthKm: (json['depth_km'] as num?)?.toInt(),
      sourceName: source is Map<String, dynamic>
          ? source['name']?.toString()
          : null,
      publishedAt: DateTime.tryParse(json['published_at']?.toString() ?? ''),
      expiresAt: DateTime.tryParse(json['expires_at']?.toString() ?? ''),
    );
  }

  /// Label ringkas untuk kartu riwayat, mis. "Gempa M5.5 · 55 km".
  String get magnitudeLabel {
    final parts = <String>[];
    if (magnitude != null) parts.add('M${_trim(magnitude!)}');
    if (depthKm != null) parts.add('$depthKm km');
    return parts.join(' · ');
  }

  static String _trim(double value) =>
      value == value.roundToDouble() ? value.toStringAsFixed(0) : value.toStringAsFixed(1);
}

/// Hasil satu jendela waktu peringatan.
///
/// [available] membedakan "berhasil dimuat (boleh kosong)" dari "gagal dimuat".
/// Tanpa pembeda ini, kegagalan jaringan akan tampil seolah-olah tidak ada bencana.
class AlertFeed {
  final List<AlertItem> active;
  final List<AlertItem> history;
  final bool available;

  const AlertFeed({
    this.active = const [],
    this.history = const [],
    this.available = false,
  });

  static const AlertFeed unavailable = AlertFeed();

  bool get isEmpty => active.isEmpty && history.isEmpty;
}

/// Status darurat terkini dari `GET /api/alerts/latest/`.
///
/// [available] memisahkan "berhasil dimuat" dari "gagal dimuat" agar UI tidak
/// menampilkan kondisi aman hanya karena jaringan mati.
class AlertStatus {
  /// Alert terbaru, atau null bila backend tidak menemukan alert aktif.
  final AlertItem? alert;

  /// True bila backend menilai gempa besar / alert petugas sedang berlangsung.
  final bool isEmergency;

  /// Waktu data sumber (BMKG) terakhir diperbarui, untuk label "data per ...".
  final DateTime? sourceUpdatedAt;

  final bool available;

  const AlertStatus({
    this.alert,
    this.isEmergency = false,
    this.sourceUpdatedAt,
    this.available = false,
  });

  static const AlertStatus unavailable = AlertStatus();
}

/// Repository peringatan: peringatan aktif + riwayat N hari terakhir.

///
/// Kontrak backend: `GET /api/alerts/` dengan `status`, `days`, dan `page_size`.
/// Tidak ada endpoint baru yang dibuat.
class AlertRepository {
  static final AlertRepository instance = AlertRepository();

  final ApiClient? client;

  /// Jendela riwayat yang ditampilkan di aplikasi.
  static const int historyDays = 30;

  AlertRepository({this.client});

  ApiClient get _api => client ?? ApiClient();

  /// Mengambil peringatan aktif dan riwayat [historyDays] hari.
  ///
  /// Kegagalan jaringan menghasilkan [AlertFeed.unavailable], bukan daftar kosong.
  Future<AlertFeed> fetchFeed() async {
    try {
      final active = await _fetch(status: 'active');
      if (active == null) return AlertFeed.unavailable;

      final history = await _fetch(status: 'all', days: historyDays);
      if (history == null) return AlertFeed.unavailable;

      return AlertFeed(active: active, history: history, available: true);
    } catch (e) {
      debugPrint('Gagal memuat peringatan: $e');
      return AlertFeed.unavailable;
    }
  }

  /// Mengambil status darurat terkini dari `GET /api/alerts/latest/`.
  ///
  /// Kegagalan jaringan menghasilkan [AlertStatus.unavailable], bukan status aman.
  Future<AlertStatus> fetchStatus() async {
    try {
      // ApiClient sudah membuka amplop `{status, data}` dan mengembalikan `data`.
      final data = await _api.get(
        ApiConfig.alertsLatest,
        requiresAuth: false,
      );
      if (data is! Map<String, dynamic>) return AlertStatus.unavailable;

      final rawAlert = data['alert'];
      return AlertStatus(
        alert: rawAlert is Map<String, dynamic>
            ? AlertItem.fromJson(rawAlert)
            : null,
        isEmergency: data['is_emergency'] == true,
        sourceUpdatedAt: DateTime.tryParse(
          data['source_updated_at']?.toString() ?? '',
        ),
        available: true,
      );
    } catch (e) {
      debugPrint('Gagal memuat status darurat: $e');
      return AlertStatus.unavailable;
    }
  }

  /// Mengembalikan null bila respons tidak dapat diproses.

  Future<List<AlertItem>?> _fetch({required String status, int? days}) async {
    final params = <String, dynamic>{'status': status, 'page_size': 30};
    if (days != null) params['days'] = days;

    try {
      final response = await _api.get(
        ApiConfig.alerts,
        queryParams: params,
        requiresAuth: false,
      );

      final results = extractResults(response);
      if (results == null) return null;
      return results.map(AlertItem.fromJson).whereType<AlertItem>().toList();
    } catch (e) {
      debugPrint('Gagal memuat daftar peringatan: $e');
      return null;
    }
  }

  /// Menerima amplop paginasi (`results` di level atas) maupun list di `data`.
  ///
  /// Mengembalikan `null` bila bentuk respons tidak dikenali — pemanggil wajib
  /// memperlakukannya sebagai "gagal dimuat", bukan "tidak ada data".
  static List<Map<String, dynamic>>? extractResults(dynamic response) {
    if (response is Map<String, dynamic>) {
      final results = response['results'];
      if (results is List) return results.whereType<Map<String, dynamic>>().toList();
      return null;
    }
    if (response is List) return response.whereType<Map<String, dynamic>>().toList();
    return null;
  }
}

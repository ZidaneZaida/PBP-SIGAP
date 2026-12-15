import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'api_config.dart';
import 'session_events.dart';
import 'token_manager.dart';

/// Exception khusus untuk kesalahan respon dari Backend SIGAP.
class ApiException implements Exception {
  final int statusCode;
  final String code;
  final String message;
  final Map<String, dynamic>? errors;

  ApiException({
    required this.statusCode,
    required this.code,
    required this.message,
    this.errors,
  });

  /// Mengambil pesan error pertama bila ada dictionary `errors`.
  String get firstErrorMessage {
    if (errors != null && errors!.isNotEmpty) {
      final firstVal = errors!.values.first;
      if (firstVal is List && firstVal.isNotEmpty) {
        return firstVal.first.toString();
      }
      return firstVal.toString();
    }
    return message;
  }

  @override
  String toString() => message;
}

/// HTTP Client terpadu untuk berkomunikasi dengan Django REST API.
///
/// Mendukung auto-refresh JWT single-flight pada respons `401` sehingga
/// permintaan paralel tidak memicu rotasi token ganda.
class ApiClient {
  static final ApiClient _instance = ApiClient._internal();
  factory ApiClient() => _instance;
  ApiClient._internal() : _client = http.Client();

  final http.Client _client;
  final Duration _timeout = const Duration(seconds: 15);
  Future<bool>? _ongoingRefresh;

  /// Klien dengan transport khusus untuk pengujian kontrak HTTP.
  ApiClient.forTest(http.Client client) : _client = client;

  Uri _buildUri(String path, [Map<String, dynamic>? queryParams]) {
    final cleanBase = ApiConfig.baseUrl.endsWith('/')
        ? ApiConfig.baseUrl.substring(0, ApiConfig.baseUrl.length - 1)
        : ApiConfig.baseUrl;
    final cleanPath = path.startsWith('/') ? path : '/$path';
    final fullUrl = '$cleanBase$cleanPath';

    if (queryParams == null || queryParams.isEmpty) {
      return Uri.parse(fullUrl);
    }
    final normalized = queryParams.map((k, v) => MapEntry(k, v.toString()));
    return Uri.parse(fullUrl).replace(queryParameters: normalized);
  }

  Future<Map<String, String>> _headers({bool requiresAuth = true}) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };

    if (requiresAuth) {
      final token = await TokenManager.getAccessToken();
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
    }
    return headers;
  }

  dynamic _processResponse(http.Response response) {
    dynamic jsonBody;
    try {
      jsonBody = jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      jsonBody = null;
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (jsonBody is Map<String, dynamic>) {
        // Jika format amplop DRF SIGAP {status: "success", data: ...}
        if (jsonBody.containsKey('data')) {
          return jsonBody['data'];
        }
        // Jika format paginasi {status: "success", results: [...], count: 10}
        if (jsonBody.containsKey('results')) {
          return jsonBody;
        }
        return jsonBody;
      }
      return jsonBody;
    }

    // Penanganan error response
    String code = 'UNKNOWN_ERROR';
    String message = 'Terjadi kesalahan pada server (${response.statusCode}).';
    Map<String, dynamic>? errors;

    if (jsonBody is Map<String, dynamic>) {
      code = jsonBody['code']?.toString() ?? code;
      message = jsonBody['message']?.toString() ?? message;
      if (jsonBody['errors'] is Map<String, dynamic>) {
        errors = jsonBody['errors'] as Map<String, dynamic>;
      }
    }

    throw ApiException(
      statusCode: response.statusCode,
      code: code,
      message: message,
      errors: errors,
    );
  }

  Future<T> _wrapNetworkCall<T>(Future<T> Function() call) async {
    try {
      return await call().timeout(_timeout);
    } on TimeoutException {
      throw ApiException(
        statusCode: 408,
        code: 'TIMEOUT',
        message: 'Koneksi ke server timeout. Silakan periksa jaringan Anda.',
      );
    } on SocketException {
      throw ApiException(
        statusCode: 503,
        code: 'CONNECTION_REFUSED',
        message:
            'Tidak dapat terhubung ke server SIGAP. Periksa koneksi internet Anda.',
      );
    } catch (e) {
      if (e is ApiException) rethrow;
      if (kDebugMode) {
        debugPrint('Network error: $e');
      }
      throw ApiException(
        statusCode: 0,
        code: 'NETWORK_ERROR',
        message: 'Gagal menghubungi server. Silakan coba beberapa saat lagi.',
      );
    }
  }

  /// Menjalankan refresh token JWT secara single-flight agar request paralel
  /// tidak memicu rotasi token ganda.
  Future<bool> _tryRefreshTokensSingleFlight() {
    final inflight = _ongoingRefresh;
    if (inflight != null) {
      return inflight;
    }
    final future = _performTokenRefresh().whenComplete(() {
      _ongoingRefresh = null;
    });
    _ongoingRefresh = future;
    return future;
  }

  Future<bool> _performTokenRefresh() async {
    final refreshToken = await TokenManager.getRefreshToken();
    if (refreshToken == null || refreshToken.isEmpty) {
      return false;
    }

    final uri = _buildUri(ApiConfig.refresh);
    final response = await _client
        .post(
          uri,
          headers: const <String, String>{
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          body: jsonEncode({'refresh': refreshToken}),
        )
        .timeout(_timeout);

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final parsed = _processResponse(response);
      if (parsed is Map<String, dynamic>) {
        final newAccess = parsed['access']?.toString() ?? '';
        final newRefresh = parsed['refresh']?.toString() ?? refreshToken;
        if (newAccess.isNotEmpty) {
          await TokenManager.saveTokens(access: newAccess, refresh: newRefresh);
          return true;
        }
      }
    }

    if (response.statusCode == 400 || response.statusCode == 401) {
      await TokenManager.clear();
      SessionEvents.instance.emitExpired();
      return false;
    }

    return false;
  }

  /// Mengirim request lewat [sender] dan melakukan auto-refresh JWT + 1x retry saat 401.
  Future<dynamic> _sendRequest(
    Future<http.Response> Function(Map<String, String> headers) sender, {
    required bool requiresAuth,
  }) async {
    return _wrapNetworkCall(() async {
      final headers = await _headers(requiresAuth: requiresAuth);
      final response = await sender(headers);

      if (response.statusCode == 401 && requiresAuth) {
        final refreshToken = await TokenManager.getRefreshToken();
        if (refreshToken != null && refreshToken.isNotEmpty) {
          final refreshed = await _tryRefreshTokensSingleFlight();
          if (refreshed) {
            final updatedHeaders = await _headers(requiresAuth: true);
            final retryResponse = await sender(updatedHeaders);
            return _processResponse(retryResponse);
          }
        }
      }
      return _processResponse(response);
    });
  }

  /// Request GET.
  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParams,
    bool requiresAuth = true,
  }) {
    final uri = _buildUri(path, queryParams);
    return _sendRequest(
      (headers) => _client.get(uri, headers: headers),
      requiresAuth: requiresAuth,
    );
  }

  /// Request POST.
  Future<dynamic> post(
    String path, {
    Map<String, dynamic>? body,
    bool requiresAuth = true,
  }) {
    final uri = _buildUri(path);
    final encoded = body != null ? jsonEncode(body) : null;
    return _sendRequest(
      (headers) => _client.post(uri, headers: headers, body: encoded),
      requiresAuth: requiresAuth,
    );
  }

  /// Request PATCH.
  Future<dynamic> patch(
    String path, {
    Map<String, dynamic>? body,
    bool requiresAuth = true,
  }) {
    final uri = _buildUri(path);
    final encoded = body != null ? jsonEncode(body) : null;
    return _sendRequest(
      (headers) => _client.patch(uri, headers: headers, body: encoded),
      requiresAuth: requiresAuth,
    );
  }

  /// Request PUT (dipakai untuk operasi idempoten seperti menyimpan alias).
  Future<dynamic> put(
    String path, {
    Map<String, dynamic>? body,
    bool requiresAuth = true,
  }) {
    final uri = _buildUri(path);
    final encoded = body != null ? jsonEncode(body) : null;
    return _sendRequest(
      (headers) => _client.put(uri, headers: headers, body: encoded),
      requiresAuth: requiresAuth,
    );
  }

  /// Request DELETE dengan dukungan body opsional (mis. re-autentikasi hapus akun).
  Future<dynamic> delete(
    String path, {
    Map<String, dynamic>? body,
    bool requiresAuth = true,
  }) {
    final uri = _buildUri(path);
    final encoded = body != null ? jsonEncode(body) : null;
    return _sendRequest(
      (headers) => _client.delete(uri, headers: headers, body: encoded),
      requiresAuth: requiresAuth,
    );
  }

  /// Mengirim berkas tunggal via `multipart/form-data` ke endpoint [path],
  /// dengan opsional [fields] teks tambahan.
  ///
  /// [mimeType] wajib sesuai tipe gambar yang didukung server (mis. `image/jpeg`).
  Future<dynamic> postMultipart(
    String path, {
    required String fieldName,
    required List<int> bytes,
    required String filename,
    required String mimeType,
    Map<String, String>? fields,
    bool requiresAuth = true,
  }) {
    final uri = _buildUri(path);
    return _sendRequest((headers) async {
      final request = http.MultipartRequest('POST', uri);
      final uploadHeaders = Map<String, String>.from(headers)
        ..remove('Content-Type');
      request.headers.addAll(uploadHeaders);
      if (fields != null && fields.isNotEmpty) {
        request.fields.addAll(fields);
      }
      request.files.add(
        http.MultipartFile.fromBytes(
          fieldName,
          bytes,
          filename: filename,
          contentType: MediaType.parse(mimeType),
        ),
      );
      final streamed = await _client.send(request);
      return http.Response.fromStream(streamed);
    }, requiresAuth: requiresAuth);
  }
}

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sigap/core/network/api_client.dart';
import 'package:sigap/features/alerts/data/alert_repository.dart';

/// Memastikan tab Peringatan membedakan tiga kondisi:
/// ada peringatan, kosong, dan gagal dimuat -- bukan menyamakan semuanya "aman".
void main() {
  group('AlertItem.fromJson', () {
    test('membaca item lengkap', () {
      final item = AlertItem.fromJson({
        'id': 'abc',
        'disaster_type': 'earthquake',
        'title': 'Gempa M5.5 Pariaman',
        'status': 'active',
        'affected_area': 'Pariaman',
        'magnitude': 5.5,
        'depth_km': 55,
        'source': {'name': 'BMKG', 'source_url': 'https://data.bmkg.go.id'},
        'published_at': '2026-12-02T13:17:44Z',
      });

      expect(item, isNotNull);
      expect(item!.sourceName, 'BMKG');
      expect(item.magnitudeLabel, 'M5.5 · 55 km');
      expect(item.publishedAt, isNotNull);
    });

    test('menolak item tanpa id atau judul', () {
      expect(AlertItem.fromJson({'title': 'x'}), isNull);
      expect(AlertItem.fromJson({'id': 'a'}), isNull);
    });

    test('magnitudo kosong menghasilkan label tanpa M', () {
      final item = AlertItem.fromJson({
        'id': 'a',
        'title': 'Banjir',
        'affected_area': 'Padang',
        'depth_km': 10,
      });
      expect(item!.magnitudeLabel, '10 km');
    });
  });

  group('AlertFeed', () {
    test('default adalah tidak tersedia, bukan kosong', () {
      expect(AlertFeed.unavailable.available, isFalse);
      expect(AlertFeed.unavailable.isEmpty, isTrue);
    });

    test('feed terisi menandai available', () {
      final item = AlertItem.fromJson({
        'id': 'a',
        'title': 'Gempa',
        'affected_area': 'Padang',
      })!;
      final feed = AlertFeed(active: [item], available: true);
      expect(feed.available, isTrue);
      expect(feed.isEmpty, isFalse);
    });
  });

  group('AlertRepository._extractResults', () {
    test('menerima amplop paginasi', () {
      final results = AlertRepository.extractResults({
        'status': 'success',
        'count': 1,
        'results': [
          {'id': 'a'},
        ],
      });
      expect(results, hasLength(1));
    });

    test('menerima list langsung', () {
      final results = AlertRepository.extractResults([
        {'id': 'a'},
      ]);
      expect(results, hasLength(1));
    });

    test('bentuk tak dikenal menghasilkan null alias gagal', () {
      expect(AlertRepository.extractResults({'data': []}), isNull);
      expect(AlertRepository.extractResults('teks'), isNull);
      expect(AlertRepository.extractResults(null), isNull);
    });
  });

  group('AlertStatus', () {
    test('default adalah tidak tersedia, bukan aman', () {
      expect(AlertStatus.unavailable.available, isFalse);
      expect(AlertStatus.unavailable.isEmergency, isFalse);
      expect(AlertStatus.unavailable.alert, isNull);
    });

    test('status darurat membawa alert dan waktu sumber', () {
      final status = AlertStatus(
        alert: AlertItem.fromJson({
          'id': 'abc',
          'title': 'Gempa M5.8 Padang',
          'affected_area': 'Padang',
          'magnitude': 5.8,
        }),
        isEmergency: true,
        sourceUpdatedAt: DateTime.parse('2026-12-06T10:00:00Z'),
        available: true,
      );
      expect(status.available, isTrue);
      expect(status.isEmergency, isTrue);
      expect(status.alert!.title, 'Gempa M5.8 Padang');
      expect(status.sourceUpdatedAt, isNotNull);
    });
  });

  group('AlertRepository.fetchStatus — kontrak /api/alerts/latest/', () {
    /// Menjalankan [body] dengan transport HTTP tiruan sehingga path dan
    /// parsing respons diuji apa adanya.
    Future<T> withServer<T>(
      Future<http.Response> Function(http.Request request) handler,
      Future<T> Function(http.Client client) body,
    ) async {
      final mock = MockClient(handler);
      return http.runWithClient(() => body(mock), () => mock);
    }

    http.Response ok(dynamic data) => http.Response(
          jsonEncode({'status': 'success', 'data': data}),
          200,
          headers: {'content-type': 'application/json'},
        );

    test('memakai GET /api/alerts/latest/ dan membaca is_emergency', () async {
      late http.Request captured;
      final status = await withServer(
        (request) async {
          captured = request;
          return ok({
            'alert': {
              'id': 'x',
              'title': 'Gempa M6.0 Padang',
              'affected_area': 'Padang',
              'magnitude': 6.0,
            },
            'is_emergency': true,
            'source_updated_at': '2026-12-06T10:00:00Z',
          });
        },
        (client) => AlertRepository(client: ApiClient.forTest(client))
            .fetchStatus(),
      );

      expect(captured.method, 'GET');
      expect(captured.url.path, '/api/alerts/latest/');
      expect(status.available, isTrue);
      expect(status.isEmergency, isTrue);
      expect(status.alert!.title, 'Gempa M6.0 Padang');
      expect(status.sourceUpdatedAt, isNotNull);
    });

    test('tanpa alert aktif tetap available dan bukan darurat', () async {
      final status = await withServer(
        (request) async => ok({'alert': null, 'is_emergency': false}),
        (client) => AlertRepository(client: ApiClient.forTest(client))
            .fetchStatus(),
      );
      expect(status.available, isTrue);
      expect(status.isEmergency, isFalse);
      expect(status.alert, isNull);
    });

    test('kegagalan server => unavailable, bukan status aman', () async {
      final status = await withServer(
        (request) async => http.Response('{"message":"boom"}', 500),
        (client) => AlertRepository(client: ApiClient.forTest(client))
            .fetchStatus(),
      );
      expect(status.available, isFalse);
      expect(status.isEmergency, isFalse);
    });
  });
}

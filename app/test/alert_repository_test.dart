import 'package:flutter_test/flutter_test.dart';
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
}

import 'package:flutter_test/flutter_test.dart';
import 'package:sigap/features/alerts/data/alert_repository.dart';

/// Menjalankan repository terhadap backend SUNGGUHAN (bukan tiruan).
///
/// Hanya berjalan bila `SIGAP_E2E_BASE_URL` diisi, mis.:
///   flutter test test/alert_e2e_test.dart \
///     --dart-define=SIGAP_E2E_BASE_URL=http://127.0.0.1:8000
///
/// `ApiConfig.baseUrl` memakai `String.fromEnvironment('API_BASE_URL')`,
/// jadi jalankan dengan `--dart-define=API_BASE_URL=...` dan beri tanda
/// `SIGAP_E2E=1` agar test tidak dijalankan pada CI tanpa server.
const bool _e2eEnabled = bool.fromEnvironment('SIGAP_E2E', defaultValue: false);

void main() {
  group('E2E Alerts (backend nyata)', () {
    test(
      'feed memuat peringatan aktif + riwayat 30 hari dari server',
      () async {
        final feed = await AlertRepository.instance.fetchFeed();

        // Sumber harus benar-benar terjangkau, bukan dianggap kosong.
        expect(feed.available, isTrue,
            reason: 'Backend tidak terjangkau: cek API_BASE_URL');

        // Riwayat dibatasi jendela 30 hari.
        final batas = DateTime.now().subtract(
          const Duration(days: AlertRepository.historyDays + 1),
        );
        for (final item in feed.history) {
          if (item.publishedAt != null) {
            expect(item.publishedAt!.isBefore(batas), isFalse,
                reason: 'Item di luar jendela 30 hari: ${item.title}');
          }
        }

        // Setiap item aktif wajib punya sumber dan waktu kejadian.
        for (final item in feed.active) {
          expect(item.publishedAt, isNotNull);
          expect(item.sourceName, isNotNull);
        }
      },
      skip: _e2eEnabled ? null : 'Aktifkan dengan --dart-define=SIGAP_E2E=1',
    );
  });
}

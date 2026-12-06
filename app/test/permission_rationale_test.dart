import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sigap/widgets/permission_rationale.dart';

void main() {
  group('showPermissionRationale', () {
    /// Menyiapkan halaman dengan satu tombol yang membuka dialog rationale.
    Future<void> pumpHost(
      WidgetTester tester,
      void Function(bool) onResult,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    final ok = await showPermissionRationale(
                      context,
                      icon: Icons.camera_alt_rounded,
                      title: 'Izin Kamera Diperlukan',
                      reason: 'Kamera dipakai untuk memotret kerusakan.',
                      dataNote: 'Tidak ada foto yang dikirim diam-diam.',
                    );
                    onResult(ok);
                  },
                  child: const Text('Minta'),
                ),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('menampilkan alasan dan catatan data', (tester) async {
      await pumpHost(tester, (_) {});
      await tester.tap(find.text('Minta'));
      await tester.pumpAndSettle();

      expect(find.text('Izin Kamera Diperlukan'), findsOneWidget);
      expect(find.text('Kamera dipakai untuk memotret kerusakan.'), findsOneWidget);
      expect(find.text('Tidak ada foto yang dikirim diam-diam.'), findsOneWidget);
    });

    testWidgets('tombol Izinkan mengembalikan true', (tester) async {
      bool? hasil;
      await pumpHost(tester, (v) => hasil = v);

      await tester.tap(find.text('Minta'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Izinkan'));
      await tester.pumpAndSettle();

      expect(hasil, isTrue);
    });

    testWidgets('tombol Nanti saja mengembalikan false', (tester) async {
      bool? hasil;
      await pumpHost(tester, (v) => hasil = v);

      await tester.tap(find.text('Minta'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nanti saja'));
      await tester.pumpAndSettle();

      expect(hasil, isFalse);
    });
  });
}

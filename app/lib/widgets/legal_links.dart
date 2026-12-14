import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/network/api_config.dart';

/// Membuka halaman legal backend di browser; tampilkan URL bila gagal.
Future<void> openLegalPage(BuildContext context, String url) async {
  final messenger = ScaffoldMessenger.of(context);
  final opened = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)
      .catchError((_) => false);
  if (!opened) {
    messenger.showSnackBar(SnackBar(content: Text('Tidak bisa membuka $url')));
  }
}

/// Tautan Syarat & Ketentuan dan Kebijakan Privasi (dipakai di registrasi).
class LegalLinks extends StatelessWidget {
  const LegalLinks({super.key});

  @override
  Widget build(BuildContext context) => Wrap(
    children: [
      TextButton(
        onPressed: () => openLegalPage(context, ApiConfig.termsUrl),
        child: const Text('Baca Syarat & Ketentuan'),
      ),
      TextButton(
        onPressed: () => openLegalPage(context, ApiConfig.privacyUrl),
        child: const Text('Baca Kebijakan Privasi'),
      ),
    ],
  );
}

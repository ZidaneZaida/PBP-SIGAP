import 'package:flutter/material.dart';

/// Lembar ringkas panduan darurat gempa & tsunami yang dapat dibaca offline.
class BukuSakuSheet extends StatelessWidget {
  const BukuSakuSheet({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      child: const Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Buku Saku Darurat',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          SizedBox(height: 16),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.public, color: Colors.orange),
            title: Text(
              'Panduan Gempa',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              'Lindungi kepala, berlindung di bawah meja kokoh, dan jauhi kaca.',
            ),
          ),
          Divider(),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.waves, color: Colors.blue),
            title: Text(
              'Panduan Tsunami',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              'Evakuasi segera ke tempat tinggi (>20m) jika gempa terasa >20 detik.',
            ),
          ),
        ],
      ),
    );
  }
}

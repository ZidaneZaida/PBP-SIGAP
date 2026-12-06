import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/theme/app_colors.dart';

/// Menampilkan penjelasan singkat sebelum dialog izin sistem muncul.
///
/// Android/iOS hanya boleh menampilkan dialog izin sekali secara meyakinkan;
/// menolak tanpa tahu alasannya membuat pengguna permanen kehilangan fitur.
/// Karena itu SIGAP menjelaskan **mengapa** izin dibutuhkan dan **apa yang
/// tidak dikirim** terlebih dahulu, lalu baru meminta izin setelah pengguna
/// menekan "Izinkan".
///
/// Mengembalikan `true` bila pengguna menekan "Izinkan".
Future<bool> showPermissionRationale(
  BuildContext context, {
  required IconData icon,
  required String title,
  required String reason,
  required String dataNote,
  String allowLabel = 'Izinkan',
  String denyLabel = 'Nanti saja',
}) async {
  final accepted = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      icon: Icon(icon, color: AppColors.primaryDark, size: 32),
      title: Text(
        title,
        textAlign: TextAlign.center,
        style: GoogleFonts.plusJakartaSans(
          fontSize: 16,
          fontWeight: FontWeight.w800,
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            reason,
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(fontSize: 13, height: 1.5),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.mintAccent.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.lock_outline_rounded,
                    size: 16, color: AppColors.primaryDark),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    dataNote,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11.5,
                      height: 1.4,
                      color: AppColors.primaryDarkest,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actionsAlignment: MainAxisAlignment.spaceBetween,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(denyLabel,
              style: GoogleFonts.plusJakartaSans(
                  fontSize: 12.5, color: AppColors.textSlate)),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          style: FilledButton.styleFrom(backgroundColor: AppColors.primaryDark),
          child: Text(allowLabel,
              style: GoogleFonts.plusJakartaSans(
                  fontSize: 12.5, fontWeight: FontWeight.w800)),
        ),
      ],
    ),
  );
  return accepted ?? false;
}

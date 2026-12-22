import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/network/api_config.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/screens/login_screen.dart';
import '../../../auth/presentation/screens/register_screen.dart';

/// Halaman landing responsif khusus versi Web SIGAP.
///
/// Pengunjung browser tidak langsung masuk ke formulir login, melainkan melihat
/// ringkasan fungsi aplikasi, batasan platform Web vs Android, tautan Panel
/// Petugas, serta tombol untuk masuk atau mengunduh APK Android.
class WebLandingScreen extends StatelessWidget {
  const WebLandingScreen({super.key});

  /// Tautan folder Google Drive tempat APK rilis SIGAP dibagikan.
  static const String apkDownloadUrl =
      'https://drive.google.com/drive/folders/1NnhGwi1X-FpuOYvRCfs5s4aAwL7afrm7?usp=sharing';

  void _openLogin(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
    );
  }

  void _openRegister(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const RegisterScreen()),
    );
  }

  Future<void> _launchExternal(BuildContext context, String rawUrl) async {
    final uri = Uri.parse(rawUrl);
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && context.mounted) {
        _showLaunchError(context, rawUrl);
      }
    } catch (_) {
      if (context.mounted) {
        _showLaunchError(context, rawUrl);
      }
    }
  }

  void _showLaunchError(BuildContext context, String rawUrl) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text('Tidak dapat membuka tautan: $rawUrl'),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundCream,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final isDesktop = width >= 880;
          final isTabletOrUp = width >= 760;
          final isNavExpanded = width >= 640;

          return Column(
            children: [
              _TopNavBar(
                isExpanded: isNavExpanded,
                onLoginTap: () => _openLogin(context),
                onRegisterTap: () => _openRegister(context),
                onOfficerPanelTap: () => _launchExternal(
                  context,
                  '${ApiConfig.baseUrl}/panel-petugas/',
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1120),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: isDesktop ? 32 : 20,
                          vertical: isDesktop ? 44 : 28,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _HeroSection(
                              isDesktop: isDesktop,
                              onLoginTap: () => _openLogin(context),
                              onRegisterTap: () => _openRegister(context),
                              onDownloadApkTap: () =>
                                  _launchExternal(context, apkDownloadUrl),
                              onOfficerPanelTap: () => _launchExternal(
                                context,
                                '${ApiConfig.baseUrl}/panel-petugas/',
                              ),
                            ),
                            SizedBox(height: isDesktop ? 56 : 40),
                            _FeaturesSection(isTwoColumn: isTabletOrUp),
                            SizedBox(height: isDesktop ? 48 : 36),
                            _ExhibitionStrip(
                              isDesktop: isDesktop,
                              onLoginTap: () => _openLogin(context),
                              onDownloadApkTap: () =>
                                  _launchExternal(context, apkDownloadUrl),
                            ),
                            const SizedBox(height: 36),
                            _FooterBar(
                              isCompact: !isNavExpanded,
                              onPrivacyTap: () =>
                                  _launchExternal(context, ApiConfig.privacyUrl),
                              onTermsTap: () =>
                                  _launchExternal(context, ApiConfig.termsUrl),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _TopNavBar extends StatelessWidget {
  final bool isExpanded;
  final VoidCallback onLoginTap;
  final VoidCallback onRegisterTap;
  final VoidCallback onOfficerPanelTap;

  const _TopNavBar({
    required this.isExpanded,
    required this.onLoginTap,
    required this.onRegisterTap,
    required this.onOfficerPanelTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: AppColors.backgroundCream,
        border: Border(
          bottom: BorderSide(color: AppColors.borderLight, width: 1),
        ),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: isExpanded ? 32 : 20,
              vertical: 14,
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.asset(
                    'assets/logo_sigap.png',
                    width: 36,
                    height: 36,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Container(
                      width: 36,
                      height: 36,
                      color: AppColors.primaryDark,
                      child: const Icon(
                        Icons.shield_rounded,
                        color: AppColors.textWhite,
                        size: 20,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'SIGAP',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                        color: AppColors.primaryDarkest,
                        height: 1.1,
                      ),
                    ),
                    Text(
                      'Kota Padang',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSlate,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                if (isExpanded) ...[
                  TextButton(
                    onPressed: onOfficerPanelTap,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.primaryDark,
                    ),
                    child: Text(
                      'Panel Petugas',
                      style: GoogleFonts.plusJakartaSans(
                        fontWeight: FontWeight.w600,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: onRegisterTap,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.primaryDark,
                      side: const BorderSide(color: AppColors.borderLight),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                    ),
                    child: Text(
                      'Daftar',
                      style: GoogleFonts.plusJakartaSans(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                FilledButton(
                  onPressed: onLoginTap,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primaryDark,
                    foregroundColor: AppColors.textWhite,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 12,
                    ),
                  ),
                  child: Text(
                    'Masuk',
                    style: GoogleFonts.plusJakartaSans(
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HeroSection extends StatelessWidget {
  final bool isDesktop;
  final VoidCallback onLoginTap;
  final VoidCallback onRegisterTap;
  final VoidCallback onDownloadApkTap;
  final VoidCallback onOfficerPanelTap;

  const _HeroSection({
    required this.isDesktop,
    required this.onLoginTap,
    required this.onRegisterTap,
    required this.onDownloadApkTap,
    required this.onOfficerPanelTap,
  });

  @override
  Widget build(BuildContext context) {
    final copyColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'KOTA PADANG  •  KESIAPSIAGAAN BENCANA',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.1,
            color: AppColors.primary,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Satu tempat untuk pantau gempa, cek shelter tsunami, dan pastikan kabar keluarga.',
          style: GoogleFonts.plusJakartaSans(
            fontSize: isDesktop ? 36 : 26,
            fontWeight: FontWeight.w800,
            height: 1.18,
            color: AppColors.primaryDarkest,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'SIGAP menyatukan info gempa dan cuaca BMKG, peta zona risiko Kota Padang, '
          'pemindaian kerusakan bangunan offline di Android, serta suar SOS saat '
          'sinyal seluler padam.',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 15.5,
            height: 1.6,
            color: AppColors.textSlate,
          ),
        ),
        const SizedBox(height: 24),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            FilledButton.icon(
              onPressed: onLoginTap,
              icon: const Icon(Icons.login_rounded, size: 18),
              label: Text(
                'Masuk ke Aplikasi Web',
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.w700,
                  fontSize: 14.5,
                ),
              ),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primaryDark,
                foregroundColor: AppColors.textWhite,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 15,
                ),
              ),
            ),
            OutlinedButton.icon(
              onPressed: onDownloadApkTap,
              icon: const Icon(Icons.android_rounded, size: 19),
              label: Text(
                'Unduh APK Android (v1.0.0)',
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.w700,
                  fontSize: 14.5,
                ),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primaryDark,
                backgroundColor: AppColors.textWhite,
                side: const BorderSide(color: AppColors.primary, width: 1.2),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 15,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Belum punya akun warga? ',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 13.5,
                color: AppColors.textSlate,
              ),
            ),
            InkWell(
              onTap: onRegisterTap,
              borderRadius: BorderRadius.circular(4),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
                child: Text(
                  'Daftar di sini',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primaryDark,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );

    final capabilityCard = _PlatformCapabilityCard(
      onOfficerPanelTap: onOfficerPanelTap,
    );

    if (isDesktop) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(flex: 6, child: copyColumn),
          const SizedBox(width: 40),
          Expanded(flex: 5, child: capabilityCard),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        copyColumn,
        const SizedBox(height: 28),
        capabilityCard,
      ],
    );
  }
}

class _PlatformCapabilityCard extends StatelessWidget {
  final VoidCallback onOfficerPanelTap;

  const _PlatformCapabilityCard({required this.onOfficerPanelTap});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppColors.primaryDark,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                padding: const EdgeInsets.all(4),
                decoration: const BoxDecoration(
                  color: AppColors.textWhite,
                  shape: BoxShape.circle,
                ),
                child: ClipOval(
                  child: Image.asset(
                    'assets/logo_sigap.png',
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const Icon(
                      Icons.shield_rounded,
                      color: AppColors.primaryDark,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'SIGAP v1.0.0',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textWhite,
                      ),
                    ),
                    Text(
                      'Android & Web • Kota Padang',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textMint,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const Divider(color: Colors.white24, height: 1),
          const SizedBox(height: 16),
          const _CapabilityRow(
            title: 'Gempa & Cuaca BMKG Real-Time',
            platformLabel: 'Web & Android',
            isAndroidOnly: false,
          ),
          const SizedBox(height: 12),
          const _CapabilityRow(
            title: 'Peta Risiko & 12 Titik Shelter',
            platformLabel: 'Web & Android',
            isAndroidOnly: false,
          ),
          const SizedBox(height: 12),
          const _CapabilityRow(
            title: 'Grup Keluarga & Status Aman',
            platformLabel: 'Web & Android',
            isAndroidOnly: false,
          ),
          const SizedBox(height: 12),
          const _CapabilityRow(
            title: 'SIGAP-Vision AI & Suar SOS BLE',
            platformLabel: 'Khusus Android',
            isAndroidOnly: true,
          ),
          const SizedBox(height: 18),
          const Divider(color: Colors.white24, height: 1),
          const SizedBox(height: 12),
          InkWell(
            onTap: onOfficerPanelTap,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  const Icon(
                    Icons.campaign_outlined,
                    size: 18,
                    color: AppColors.textMint,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Panel Petugas BPBD (Kirim Alert FCM)',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textMint,
                      ),
                    ),
                  ),
                  const Icon(
                    Icons.open_in_new_rounded,
                    size: 16,
                    color: AppColors.textMint,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CapabilityRow extends StatelessWidget {
  final String title;
  final String platformLabel;
  final bool isAndroidOnly;

  const _CapabilityRow({
    required this.title,
    required this.platformLabel,
    required this.isAndroidOnly,
  });

  @override
  Widget build(BuildContext context) {
    final badgeBg = isAndroidOnly
        ? AppColors.alertTerracotta.withValues(alpha: 0.25)
        : AppColors.safeGreen.withValues(alpha: 0.22);
    final badgeBorder = isAndroidOnly
        ? AppColors.alertBorderPeach.withValues(alpha: 0.6)
        : AppColors.safeGreen.withValues(alpha: 0.65);

    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: AppColors.textWhite,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: badgeBg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: badgeBorder),
          ),
          child: Text(
            platformLabel,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: AppColors.textWhite,
            ),
          ),
        ),
      ],
    );
  }
}

class _FeaturesSection extends StatelessWidget {
  final bool isTwoColumn;

  const _FeaturesSection({required this.isTwoColumn});

  static const _items = [
    (
      icon: Icons.notifications_active_outlined,
      title: 'Pantau BMKG & Peringatan Dini',
      description:
          'Menampilkan info gempa terkini, prakiraan cuaca Kota Padang, serta peringatan darurat prioritas tinggi dari Panel Petugas.',
    ),
    (
      icon: Icons.map_outlined,
      title: 'Peta Siaga & Shelter Evakuasi',
      description:
          'Peta digital zona risiko bencana, 12 titik shelter/posko contoh, dan sebaran laporan kerusakan terverifikasi. Data posko masih menunggu verifikasi resmi BPBD.',
    ),
    (
      icon: Icons.document_scanner_outlined,
      title: 'SIGAP-Vision (AI On-Device)',
      description:
          'Model MobileNetV3Small (1,86 MB) berjalan offline di HP Android untuk memilah retakan dinding atau kolom (ringan, sedang, kritis) lalu tersinkron saat internet kembali.',
    ),
    (
      icon: Icons.groups_outlined,
      title: 'Grup Keluarga & Suar SOS',
      description:
          'Bagikan status Aman atau Butuh Bantuan dengan panggilan pribadi antar anggota, ditambah Suar BLE SIGAP-SOS, sirene akustik, dan strobo Morse di APK Android.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'FITUR UTAMA SIGAP',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.0,
            color: AppColors.primary,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Dirancang untuk kondisi normal hingga jaringan terputus',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            color: AppColors.primaryDarkest,
          ),
        ),
        const SizedBox(height: 20),
        if (isTwoColumn) ...[
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _FeatureCard(data: _items[0])),
                const SizedBox(width: 16),
                Expanded(child: _FeatureCard(data: _items[1])),
              ],
            ),
          ),
          const SizedBox(height: 16),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _FeatureCard(data: _items[2])),
                const SizedBox(width: 16),
                Expanded(child: _FeatureCard(data: _items[3])),
              ],
            ),
          ),
        ] else
          Column(
            children: [
              for (var i = 0; i < _items.length; i++) ...[
                _FeatureCard(data: _items[i]),
                if (i < _items.length - 1) const SizedBox(height: 14),
              ],
            ],
          ),
      ],
    );
  }
}

class _FeatureCard extends StatelessWidget {
  final ({IconData icon, String title, String description}) data;

  const _FeatureCard({required this.data});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.textWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppColors.mintAccent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              data.icon,
              size: 22,
              color: AppColors.primaryDark,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  data.title,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primaryDarkest,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  data.description,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13.5,
                    height: 1.55,
                    color: AppColors.textSlate,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ExhibitionStrip extends StatelessWidget {
  final bool isDesktop;
  final VoidCallback onLoginTap;
  final VoidCallback onDownloadApkTap;

  const _ExhibitionStrip({
    required this.isDesktop,
    required this.onLoginTap,
    required this.onDownloadApkTap,
  });

  @override
  Widget build(BuildContext context) {
    final textBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Pameran Proyek Akhir — Gedung RSG FT UNP',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: AppColors.primaryDarkest,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Coba langsung aplikasi web sekarang atau unduh APK Android untuk '
          'menguji pemindaian AI offline dan Suar SOS.',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13.5,
            height: 1.5,
            color: AppColors.textSlate,
          ),
        ),
      ],
    );

    final buttons = Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        FilledButton(
          onPressed: onLoginTap,
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.primaryDark,
            foregroundColor: AppColors.textWhite,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          ),
          child: Text(
            'Masuk Aplikasi Web',
            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
          ),
        ),
        OutlinedButton(
          onPressed: onDownloadApkTap,
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.primaryDark,
            backgroundColor: AppColors.textWhite,
            side: const BorderSide(color: AppColors.primary),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          ),
          child: Text(
            'Unduh APK Android',
            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppColors.mintAccent,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: isDesktop
          ? Row(
              children: [
                Expanded(child: textBlock),
                const SizedBox(width: 24),
                buttons,
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                textBlock,
                const SizedBox(height: 16),
                buttons,
              ],
            ),
    );
  }
}

class _FooterBar extends StatelessWidget {
  final bool isCompact;
  final VoidCallback onPrivacyTap;
  final VoidCallback onTermsTap;

  const _FooterBar({
    required this.isCompact,
    required this.onPrivacyTap,
    required this.onTermsTap,
  });

  @override
  Widget build(BuildContext context) {
    final brandText = Text(
      'SIGAP • Tim Naraya (Ahmad Zaki & Zidane Zaida)',
      style: GoogleFonts.plusJakartaSans(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: AppColors.textSlate,
      ),
    );

    final links = Wrap(
      spacing: 16,
      children: [
        InkWell(
          onTap: onPrivacyTap,
          child: Text(
            'Kebijakan Privasi',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppColors.primaryDark,
            ),
          ),
        ),
        InkWell(
          onTap: onTermsTap,
          child: Text(
            'Ketentuan Layanan',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppColors.primaryDark,
            ),
          ),
        ),
      ],
    );

    return Container(
      padding: const EdgeInsets.only(top: 18),
      decoration: const BoxDecoration(
        border: Border(
          top: BorderSide(color: AppColors.borderLight, width: 1),
        ),
      ),
      child: isCompact
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                brandText,
                const SizedBox(height: 8),
                links,
              ],
            )
          : Row(
              children: [
                Expanded(child: brandText),
                links,
              ],
            ),
    );
  }
}

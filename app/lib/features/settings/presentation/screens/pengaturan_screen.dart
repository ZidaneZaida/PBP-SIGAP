import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:latlong2/latlong.dart';
import 'package:sigap/core/network/api_client.dart';
import 'package:sigap/core/network/api_config.dart';
import 'package:sigap/core/theme/app_colors.dart';
import 'package:sigap/features/auth/data/auth_service.dart';
import 'package:sigap/features/auth/presentation/screens/login_screen.dart';
import 'package:sigap/features/profile/presentation/screens/profile_screen.dart';
import 'package:sigap/features/settings/presentation/widgets/account_security_sheets.dart';
import 'package:sigap/widgets/checklist_tas_siaga.dart';
import 'package:sigap/widgets/legal_links.dart';
import 'package:sigap/widgets/location_picker.dart';

/// Layar Pengaturan akun, preferensi notifikasi, kesiapsiagaan, dan keamanan.
class PengaturanScreen extends StatefulWidget {
  final VoidCallback? onNavigateToDashboard;
  final VoidCallback? onNavigateToAlerts;
  final VoidCallback? onNavigateToMap;
  final VoidCallback? onNavigateToFamily;
  final AuthService? authService;
  final ApiClient? apiClient;

  const PengaturanScreen({
    super.key,
    this.onNavigateToDashboard,
    this.onNavigateToAlerts,
    this.onNavigateToMap,
    this.onNavigateToFamily,
    this.authService,
    this.apiClient,
  });

  @override
  State<PengaturanScreen> createState() => _PengaturanScreenState();
}

class _PengaturanScreenState extends State<PengaturanScreen> {
  static const _prefLabels = {
    'alert_enabled': 'Peringatan',
    'news_enabled': 'Berita',
    'family_enabled': 'Keluarga',
  };

  static const _prefSubtitles = {
    'alert_enabled': 'Info gempa & peringatan darurat',
    'news_enabled': 'Artikel kesiapsiagaan Kota Padang',
    'family_enabled': 'Kabar keselamatan & undangan grup',
  };

  static const _locationDescriptions = {
    'ask': 'Pilih GPS atau titik peta tiap kali diperlukan',
    'gps': 'Gunakan GPS perangkat bila izin lokasi aktif',
    'manual': 'Tentukan titik sendiri secara manual di peta',
  };

  static const _locationIcons = {
    'ask': Icons.help_outline_rounded,
    'gps': Icons.gps_fixed_rounded,
    'manual': Icons.map_outlined,
  };

  late final ApiClient _api = widget.apiClient ?? ApiClient();
  Map<String, dynamic>? _prefData;
  LatLng? _manualPoint;
  bool _loadingPrefs = true;
  bool _prefsError = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadPrefs();
    _loadSavedPoint();
  }

  Future<void> _loadSavedPoint() async {
    final saved = await LocationPicker.loadSavedManualPoint();
    if (mounted && saved != null) {
      setState(() => _manualPoint = saved);
    }
  }

  Map<String, dynamic> _parse(dynamic data) {
    final rawMethod = data['location_method']?.toString() ?? 'ask';
    return {
      for (final key in _prefLabels.keys) key: data[key] as bool,
      'location_method':
          locationMethods.containsKey(rawMethod) ? rawMethod : 'ask',
    };
  }

  Future<void> _loadPrefs() async {
    if (mounted) {
      setState(() {
        _loadingPrefs = true;
        _prefsError = false;
      });
    }
    try {
      final data = _parse(await _api.get(ApiConfig.preferences));
      if (!mounted) return;
      final savedMethod = await LocationPicker.loadSavedLocationMethod();
      final serverMethod = data['location_method'] as String;
      if (savedMethod != serverMethod) {
        await LocationPicker.saveLocationMethod(serverMethod);
      }
      if (!mounted) return;
      setState(() {
        _prefData = data;
        _loadingPrefs = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingPrefs = false;
        _prefsError = true;
      });
    }
  }

  Future<void> _save(String key, Object value) async {
    setState(() => _saving = true);
    try {
      final data = _parse(
        await _api.patch(ApiConfig.preferences, body: {key: value}),
      );
      if (key == 'location_method') {
        await LocationPicker.saveLocationMethod(data['location_method'] as String);
      }
      if (mounted) setState(() => _prefData = data);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Perubahan belum terkonfirmasi.')),
        );
        await _loadPrefs();
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Menampilkan bottom sheet pemilihan metode lokasi agar tidak mengalami glitch
  /// overlay dropdown di perangkat Android/Impeller.
  Future<void> _showLocationMethodSheet() async {
    final current = _prefData?['location_method'] as String? ?? 'ask';
    final selected = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Metode lokasi pilihan',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primaryDarkest,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Tutup',
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              for (final entry in locationMethods.entries) ...[
                Material(
                  color: entry.key == current
                      ? AppColors.mintSurface
                      : Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => Navigator.pop(ctx, entry.key),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: entry.key == current
                              ? AppColors.primaryDark
                              : AppColors.borderLight,
                          width: entry.key == current ? 1.4 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          _iconBadge(
                            _locationIcons[entry.key] ??
                                Icons.my_location_rounded,
                            bg: entry.key == current
                                ? AppColors.primaryDark
                                : AppColors.mintAccent,
                            fg: entry.key == current
                                ? Colors.white
                                : AppColors.primaryDark,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  entry.value,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.primaryDarkest,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _locationDescriptions[entry.key] ?? '',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11.5,
                                    color: AppColors.textSlate,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (entry.key == current)
                            const Icon(
                              Icons.check_circle_rounded,
                              color: AppColors.primaryDark,
                              size: 20,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      ),
    );
    if (selected == null || !mounted) return;
    if (selected == 'manual') {
      final choice = await Navigator.push<LocationChoice>(
        context,
        MaterialPageRoute(
          builder: (_) => LocationPicker(
            initialMethod: 'manual',
            initialPoint: _manualPoint,
            purpose:
                'Ketuk peta untuk menentukan titik lokasi pilihan Anda di perangkat ini.',
          ),
        ),
      );
      if (!mounted || choice?.point == null) return;
      setState(() => _manualPoint = choice!.point);
      await _save('location_method', 'manual');
      return;
    }
    if (selected != current && mounted) {
      await _save('location_method', selected);
    }
  }

  Future<void> _confirmLogout() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          'Keluar akun?',
          style: GoogleFonts.plusJakartaSans(
            fontWeight: FontWeight.w800,
            color: AppColors.primaryDarkest,
          ),
        ),
        content: Text(
          'Anda perlu masuk kembali untuk mengakses grup keluarga dan riwayat laporan.',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13,
            color: AppColors.textSlate,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: const Color(0xFFDC2626)),
            child: const Text('Keluar'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    await (widget.authService ?? AuthService()).logout();
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  Widget _sectionHeader(String title) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 5),
        child: Text(
          title,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.6,
            color: AppColors.textSlate,
          ),
        ),
      );

  Widget _settingsCard(List<Widget> children) => Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.borderLight),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.03),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(15),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: children,
          ),
        ),
      );

  Widget _iconBadge(
    IconData icon, {
    Color bg = AppColors.mintAccent,
    Color fg = AppColors.primaryDark,
  }) =>
      Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, size: 18, color: fg),
      );

  Widget _navTile({
    required IconData icon,
    required String title,
    String? subtitle,
    IconData trailing = Icons.chevron_right_rounded,
    Color? titleColor,
    Color iconBg = AppColors.mintAccent,
    Color iconFg = AppColors.primaryDark,
    required VoidCallback onTap,
  }) =>
      ListTile(
        dense: true,
        visualDensity: VisualDensity.compact,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
        leading: _iconBadge(icon, bg: iconBg, fg: iconFg),
        title: Text(
          title,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: titleColor ?? AppColors.primaryDarkest,
          ),
        ),
        subtitle: subtitle == null
            ? null
            : Text(
                subtitle,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11.5,
                  color: AppColors.textSlate,
                ),
              ),
        trailing: Icon(trailing, color: AppColors.textSlate, size: 20),
        onTap: onTap,
      );

  Widget _tileDivider() =>
      const Divider(height: 1, indent: 60, color: AppColors.borderLight);

  Widget _buildPreferencesCard() {
    if (_loadingPrefs && _prefData == null) {
      return _settingsCard([
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.primaryDark,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                'Memuat preferensi…',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  color: AppColors.textSlate,
                ),
              ),
            ],
          ),
        ),
      ]);
    }
    if (_prefsError || _prefData == null) {
      return _settingsCard([
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              _iconBadge(
                Icons.cloud_off_rounded,
                bg: const Color(0xFFFEF3C7),
                fg: const Color(0xFFB45309),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: _loadPrefs,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.primaryDark,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    child: const Text('Preferensi gagal dimuat · Coba lagi'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ]);
    }

    final prefData = _prefData!;
    final currentMethod = prefData['location_method'] as String;
    final baseLabel = locationMethods[currentMethod] ?? currentMethod;
    final currentMethodLabel = currentMethod == 'manual' && _manualPoint != null
        ? '$baseLabel · ${_manualPoint!.latitude.toStringAsFixed(4)}, ${_manualPoint!.longitude.toStringAsFixed(4)}'
        : baseLabel;

    return _settingsCard([
      Tooltip(
        message: 'Pilih metode lokasi',
        child: ListTile(
          dense: true,
          visualDensity: VisualDensity.compact,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          leading: _iconBadge(Icons.my_location_rounded),
          title: Text(
            'Metode lokasi pilihan',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: AppColors.primaryDarkest,
            ),
          ),
          subtitle: Text(
            currentMethodLabel,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: AppColors.primary,
            ),
          ),
          trailing: const Icon(
            Icons.chevron_right_rounded,
            color: AppColors.textSlate,
            size: 20,
          ),
          onTap: _saving ? null : _showLocationMethodSheet,
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Metode pilihan tidak memberi izin GPS atau membagikan lokasi.',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11.5,
              color: AppColors.textSlate,
            ),
          ),
        ),
      ),
      const Divider(height: 1, color: AppColors.borderLight),
      for (final entry in _prefLabels.entries.toList().asMap().entries) ...[
        if (entry.key > 0) _tileDivider(),
        SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 2,
          ),
          activeThumbColor: Colors.white,
          activeTrackColor: AppColors.primaryDark,
          title: Text(
            entry.value.value,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppColors.primaryDarkest,
            ),
          ),
          subtitle: Text(
            _prefSubtitles[entry.value.key] ?? '',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              color: AppColors.textSlate,
            ),
          ),
          value: prefData[entry.value.key] as bool,
          onChanged: _saving ? null : (v) => _save(entry.value.key, v),
        ),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundCream,
      appBar: AppBar(
        title: Text(
          'Pengaturan',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: AppColors.primaryDarkest,
          ),
        ),
        backgroundColor: AppColors.backgroundCream,
        surfaceTintColor: Colors.transparent,
        foregroundColor: AppColors.primaryDarkest,
        elevation: 0,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: AppColors.borderLight),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          _sectionHeader('AKUN'),
          _settingsCard([
            _navTile(
              icon: Icons.person_outline_rounded,
              title: 'Profil akun',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ProfileScreen()),
              ),
            ),
            _tileDivider(),
            _navTile(
              icon: Icons.lock_outline_rounded,
              title: 'Ubah kata sandi',
              onTap: () => showChangePasswordSheet(
                context,
                authService: widget.authService,
              ),
            ),
          ]),
          const SizedBox(height: 12),

          _sectionHeader('LOKASI & NOTIFIKASI'),
          _buildPreferencesCard(),
          const SizedBox(height: 12),

          _sectionHeader('KESIAPSIAGAAN & INFORMASI'),
          _settingsCard([
            _navTile(
              icon: Icons.backpack_outlined,
              title: 'Checklist Tas Siaga',
              onTap: () => showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                builder: (_) => const ChecklistTasSiagaSheet(),
              ),
            ),
            _tileDivider(),
            _navTile(
              icon: Icons.shield_outlined,
              title: 'Kebijakan Privasi & Syarat Ketentuan',
              trailing: Icons.open_in_new_rounded,
              onTap: () => openLegalPage(context, ApiConfig.privacyUrl),
            ),
          ]),
          const SizedBox(height: 12),

          _sectionHeader('SESI & KEAMANAN AKUN'),
          _settingsCard([
            _navTile(
              icon: Icons.logout_rounded,
              title: 'Keluar akun',
              onTap: _confirmLogout,
            ),
            _tileDivider(),
            _navTile(
              icon: Icons.delete_forever_outlined,
              title: 'Hapus akun',
              subtitle: 'Menghapus akun permanen dan mencabut semua sesi',
              titleColor: Colors.red.shade700,
              iconBg: const Color(0xFFFEE2E2),
              iconFg: Colors.red.shade700,
              onTap: () => showDeleteAccountSheet(
                context,
                authService: widget.authService,
              ),
            ),
          ]),
          const SizedBox(height: 14),

          // ponytail: versi ditulis manual; pakai package_info_plus bila rilis rutin.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              'SIGAP 1.0.0 · Data gempa: BMKG (data.bmkg.go.id). '
              'Bukan sistem peringatan dini resmi; ikuti arahan BMKG dan BPBD.',
              textAlign: TextAlign.center,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11.5,
                color: AppColors.textSlate,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

typedef SettingsScreen = PengaturanScreen;

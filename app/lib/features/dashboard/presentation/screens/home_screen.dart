import 'package:sigap/core/network/api_client.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:latlong2/latlong.dart';
import 'package:sigap/core/config/app_flags.dart';
import 'package:sigap/core/network/token_manager.dart';
import 'package:sigap/core/navigation/sigap_transitions.dart';
import 'package:sigap/core/services/alert_audio_service.dart';
import 'package:sigap/core/theme/app_colors.dart';
import 'package:sigap/features/alerts/data/alert_repository.dart';
import 'package:sigap/features/alerts/presentation/screens/peringatan_screen.dart';
import 'package:sigap/features/auth/data/auth_service.dart';
import 'package:sigap/features/emergency/presentation/screens/emergency_beacon_screen.dart';
import 'package:sigap/features/evacuation/data/evacuation_location_service.dart';
import 'package:sigap/features/evacuation/presentation/screens/evacuation_guide_screen.dart';
import 'package:sigap/features/family/presentation/screens/keluarga_screen.dart';
import 'package:sigap/features/map/presentation/screens/peta_screen.dart';
import 'package:sigap/features/settings/presentation/screens/pengaturan_screen.dart';
import 'package:sigap/features/profile/presentation/screens/profile_screen.dart';
import 'package:sigap/features/vision/presentation/widgets/sigap_vision_home_card.dart';
import 'package:sigap/widgets/location_picker.dart';

/// Menghitung estimasi waktu tiba gelombang tsunami (*Golden Time*) dalam menit
/// berdasarkan rumus Revisi Zidan v2.1-Finalized Bagian 7.2:
/// `Estimasi (menit) = Jarak (km) / 700 (km/jam) * 60`.
///
/// Disiapkan agar langsung dapat dipakai ketika data gempa BMKG real-time
/// dari proxy backend (BE-02) sudah terhubung.
double calculateGoldenTimeMinutes(double distanceKm) {
  if (distanceKm <= 0) return 0.0;
  return (distanceKm / 700.0) * 60.0;
}

/// Screen Utama HomeScreen (Beranda/Dashboard) SIGAP Kota Padang.
///
/// Memiliki logika kondisi (State Management) yang merender UI berbeda
/// antara "Kondisi Aman" (Normal) dan "Kondisi Darurat" (Bencana Aktif).
class HomeScreen extends StatefulWidget {
  static const int defaultGoldenTimeSeconds = 20 * 60; // 20:00 (20 menit)

  /// Interval penyegaran status darurat dari `/api/alerts/latest/`.
  static const Duration alertRefreshInterval = Duration(seconds: 60);

  static const String goldenTimeDisclaimerText =
      'Estimasi perkiraan waktu tiba tsunami, bukan peringatan resmi BMKG.';

  final String userName;
  final bool initialTsunamiWarning;

  /// Status darurat awal. Khusus demo/uji: saat true, Beranda langsung tampil
  /// darurat tanpa menunggu respons backend. Sekali `GET /api/alerts/latest/`
  /// berhasil, nilai ini ditimpa data sebenarnya.
  final bool initialEmergencyState;

  /// Tab awal saat layar dibuka. 0: Beranda, 1: Peringatan, 2: Peta, 3: Keluarga.
  ///
  /// Dipakai saat pengguna mengetuk notifikasi gempa agar langsung mendarat di
  /// tab Peringatan, bukan Beranda.
  final int initialTab;

  /// Menampilkan kontrol simulasi darurat (pill header, badge tsunami, tombol
  /// simulasi di tab Peringatan).
  ///
  /// Default mengikuti [AppFlags.enableDemoControls] agar build produksi tidak
  /// punya pemicu peringatan palsu. Parameter eksplisit dipakai oleh tes.
  final bool showDemoControls;

  /// Sumber status darurat. Null berarti `AlertRepository.instance`;
  /// dapat diisi tiruan saat pengujian widget.
  final AlertRepository? alertRepository;

  /// Klien API opsional (dipakai untuk injeksi pengujian prakiraan cuaca).
  final ApiClient? apiClient;

  const HomeScreen({
    super.key,
    this.userName = 'Warga Padang',
    this.initialTsunamiWarning = true,
    this.initialEmergencyState = false,
    this.initialTab = 0,
    this.showDemoControls = AppFlags.enableDemoControls,
    this.alertRepository,
    this.apiClient,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with SingleTickerProviderStateMixin {
  int _activeBottomNavIndex = 0; // 0: Beranda, 1: Peringatan, 2: Peta Siaga, 3: Keluarga

  // Dynamic State Management: Kondisi Aman vs Kondisi Darurat
  late bool _isEmergency;
  late bool _hasTsunamiWarning;

  /// Status darurat dari backend; null selama pemuatan pertama.
  AlertStatus? _alertStatus;

  /// Sumber status darurat; bisa diganti saat pengujian widget.
  late final AlertRepository _alertRepository =
      widget.alertRepository ?? AlertRepository.instance;

  /// Mode darurat aktif berasal dari simulasi lokal (bukan data BMKG).
  ///
  /// Dipakai untuk menampilkan pita "MODE SIMULASI — BUKAN PERINGATAN BMKG
  /// ASLI". Selalu false bila mode darurat dipicu backend.
  bool _isSimulated = false;

  /// Peringatan dari backend yang sedang ditampilkan; null bila tidak ada.
  AlertItem? get _currentAlert => _alertStatus?.alert;
  Timer? _alertStatusTimer;

  // Golden Time Countdown (Revisi Zidan Bagian 2.2.A & 7.2)
  int _goldenTimeSecondsRemaining = HomeScreen.defaultGoldenTimeSeconds;
  Timer? _goldenTimeTimer;

  // Interaktivitas & Status Pengguna
  bool _isSirenActive = false;
  late final ApiClient _api = widget.apiClient ?? ApiClient();
  String _userPhotoUrl = '';
  late String _displayUserName = widget.userName;

  /// Memuat nama dan URL foto profil terbaru dari cache lokal untuk header Beranda.
  Future<void> _loadUserHeader() async {
    try {
      final user = await TokenManager.getUserData();
      if (!mounted || user == null) return;
      final nextName = user['full_name']?.toString().trim() ?? '';
      final nextPhoto = user['photo_url']?.toString().trim() ?? '';
      setState(() {
        if (nextName.isNotEmpty) _displayUserName = nextName;
        _userPhotoUrl = nextPhoto;
      });
    } catch (_) {
      // Abaikan jika penyimpanan lokal belum tersedia di lingkungan pengujian.
    }
  }

  /// Prakiraan cuaca Beranda; gagal jaringan menghasilkan null, bukan crash.
  late Future<dynamic> _weather = _fetchWeather();

  /// Menentukan koordinat aktif untuk prakiraan cuaca sesuai metode lokasi pengguna.
  Future<LatLng?> _resolveWeatherPoint() async {
    final method = await LocationPicker.loadSavedLocationMethod();
    final manual = await LocationPicker.loadSavedManualPoint();
    if (method == 'manual' || (method == null && manual != null)) {
      return manual;
    }
    if (method == 'gps') {
      final result = await DefaultEvacuationLocationService.instance
          .fetchCurrentLocation();
      if (!result.isFallback) return result.position;
      return manual;
    }
    return null;
  }

  Future<dynamic> _fetchWeather() async {
    try {
      final target = await _resolveWeatherPoint();
      return await _api.get(
        '/api/weather/',
        queryParams: target != null
            ? {
                'lat': target.latitude.toStringAsFixed(5),
                'lon': target.longitude.toStringAsFixed(5),
              }
            : null,
        requiresAuth: false,
      );
    } catch (e) {
      debugPrint('Gagal memuat cuaca: $e');
      return null;
    }
  }

  void _reloadWeather({bool haptic = true}) {
    if (haptic) HapticFeedback.selectionClick();
    if (!mounted) return;
    final nextWeather = _fetchWeather();
    setState(() {
      _weather = nextWeather;
    });
  }

  void _handleLocationUpdated() {
    _reloadWeather(haptic: false);
  }

  Future<void> _pickWeatherArea() async {
    final savedPoint = await LocationPicker.loadSavedManualPoint();
    if (!mounted) return;
    await Navigator.push<LocationChoice>(
      context,
      MaterialPageRoute(
        builder: (_) => LocationPicker(
          initialMethod: 'manual',
          initialPoint: savedPoint,
          purpose:
              'Pilih wilayah di Kota Padang untuk prakiraan cuaca BMKG.',
        ),
      ),
    );
  }

  /// Memformat nama desa/kecamatan dan waktu slot BMKG pada kartu cuaca.
  String _formatWeatherLocation(Map<dynamic, dynamic> data) {
    final area = data['area']?.toString().trim() ?? '';
    final kec = data['kecamatan']?.toString().trim() ?? '';
    final time = _formatWeatherTime(data['time']);
    final place = kec.isNotEmpty && kec != area ? '$area, $kec' : area;
    if (place.isEmpty) return time;
    return time.isEmpty ? place : '$place · $time';
  }

  /// Memformat stempel waktu ISO8601 BMKG menjadi `HH:mm WIB`.
  String _formatWeatherTime(dynamic raw) {
    final dt = DateTime.tryParse(raw?.toString() ?? '')?.toLocal();
    if (dt == null) return raw?.toString() ?? '';
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$hh:$mm WIB';
  }

  /// Memilih ikon cuaca kontekstual dari deskripsi singkat BMKG.
  IconData _weatherIcon(String description) {
    final lower = description.toLowerCase();
    if (lower.contains('petir')) return Icons.thunderstorm_rounded;
    if (lower.contains('hujan')) return Icons.water_drop_rounded;
    if (lower.contains('cerah')) return Icons.wb_sunny_rounded;
    return Icons.wb_cloudy_rounded;
  }

  // Animasi pulsing untuk badge darurat
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _isEmergency = widget.initialEmergencyState;
    _hasTsunamiWarning = widget.initialTsunamiWarning;
    _activeBottomNavIndex = widget.initialTab.clamp(0, 3);

    _refreshAlertStatus();
    _alertStatusTimer = Timer.periodic(
      HomeScreen.alertRefreshInterval,
      (_) => _refreshAlertStatus(),
    );
    LocationPicker.locationVersion.addListener(_handleLocationUpdated);
    _loadUserHeader();
    AuthService.profileVersion.addListener(_loadUserHeader);

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);

    _pulseAnimation = Tween<double>(begin: 0.85, end: 1.05).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _syncGoldenTimeTimer(resetDuration: true);
  }

  @override
  void dispose() {
    unawaited(AlertAudioService.instance.stopSiren());
    AuthService.profileVersion.removeListener(_loadUserHeader);
    LocationPicker.locationVersion.removeListener(_handleLocationUpdated);
    _goldenTimeTimer?.cancel();
    _goldenTimeTimer = null;
    _alertStatusTimer?.cancel();
    _alertStatusTimer = null;
    _pulseController.dispose();
    super.dispose();
  }

  /// Menyegarkan status darurat dari backend lalu menyelaraskan mode tampilan.
  ///
  /// Saat gagal dimuat, status darurat sebelumnya dipertahankan: lebih aman
  /// tetap waspada daripada kembali ke "aman" hanya karena jaringan putus.
  Future<void> _refreshAlertStatus() async {
    final status = await _alertRepository.fetchStatus();
    if (!mounted || !status.available) return;

    setState(() {
      _alertStatus = status;
      if (status.isEmergency && !_isEmergency) {
        _isEmergency = true;
        _isSimulated = false;
        _syncGoldenTimeTimer(resetDuration: true);
      } else if (!status.isEmergency && _isEmergency) {
        _isEmergency = false;
        _goldenTimeTimer?.cancel();
        _goldenTimeTimer = null;
        _isSirenActive = false;
        unawaited(AlertAudioService.instance.stopSiren());
      }
    });
  }

  void _syncGoldenTimeTimer({bool resetDuration = false}) {
    _goldenTimeTimer?.cancel();
    _goldenTimeTimer = null;

    if (!_isEmergency || !_hasTsunamiWarning) {
      return;
    }

    if (resetDuration || _goldenTimeSecondsRemaining <= 0) {
      _goldenTimeSecondsRemaining = HomeScreen.defaultGoldenTimeSeconds;
    }

    _goldenTimeTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || !_isEmergency || !_hasTsunamiWarning) {
        timer.cancel();
        if (_goldenTimeTimer == timer) {
          _goldenTimeTimer = null;
        }
        return;
      }

      if (_goldenTimeSecondsRemaining <= 1) {
        timer.cancel();
        _goldenTimeTimer = null;
        setState(() {
          _goldenTimeSecondsRemaining = 0;
        });
      } else {
        setState(() {
          _goldenTimeSecondsRemaining -= 1;
        });
      }
    });
  }

  String _formatGoldenTime(int totalSeconds) {
    final safeSeconds = totalSeconds < 0 ? 0 : totalSeconds;
    final minutes = (safeSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (safeSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  /// Judul kartu darurat: judul peringatan server, atau judul simulasi.
  ///
  /// Tidak pernah mengarang magnitudo saat peringatan asli tidak tersedia;
  /// bila belum ada data, ditulis apa adanya agar warga tidak membaca angka
  /// palsu.
  String _emergencyHeadline() {
    final alert = _currentAlert;
    if (alert != null) return alert.title;
    if (_isSimulated) return '[SIMULASI] Gempa M 6.0 — Kota Padang';
    return 'Peringatan darurat aktif';
  }

  /// Baris lokasi/kedalaman dari data server, atau penanda simulasi.
  String _emergencyVicinityLine() {
    final alert = _currentAlert;
    if (alert == null) {
      return _isSimulated
          ? 'Simulasi · bukan peringatan BMKG'
          : 'Detail peringatan belum dapat dimuat';
    }

    final parts = <String>[];
    if (alert.affectedArea.isNotEmpty) parts.add(alert.affectedArea);
    if (alert.depthKm != null) parts.add('Kedalaman ${alert.depthKm} km');
    return parts.isEmpty ? 'Wilayah belum dilaporkan' : parts.join(' · ');
  }

  void _toggleEmergencyState() {
    HapticFeedback.mediumImpact();
    setState(() {
      _isEmergency = !_isEmergency;
      // Toggle lokal selalu berarti simulasi; data backend tetap yang terakhir
      // diterima sampai penyegaran berikutnya.
      _isSimulated = _isEmergency;
      if (!_isEmergency) {
        _isSirenActive = false;
      }
    });
    _syncGoldenTimeTimer(resetDuration: _isEmergency);

    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _isEmergency
              ? '🚨 Beralih ke KONDISI DARURAT (Simulasi Bencana Gempa Padang)'
              : '🟢 Beralih ke KONDISI AMAN (Status Normal Kota Padang)',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
        ),
        backgroundColor: _isEmergency ? const Color(0xFFDC2626) : const Color(0xFF15803D),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _toggleTsunamiWarning() {
    HapticFeedback.lightImpact();
    setState(() {
      _hasTsunamiWarning = !_hasTsunamiWarning;
    });
    _syncGoldenTimeTimer(resetDuration: _hasTsunamiWarning);
  }

  void _triggerSiren() {
    HapticFeedback.heavyImpact();
    setState(() {
      _isSirenActive = !_isSirenActive;
    });

    if (_isSirenActive) {
      unawaited(
        AlertAudioService.instance.startSiren().catchError(
          (Object e) => debugPrint('Gagal memutar sirene beranda: $e'),
        ),
      );
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              const Icon(Icons.campaign_rounded, color: Color(0xFFDC2626), size: 30),
              const SizedBox(width: 10),
              Text(
                'SIRINE SOS AKTIF',
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.w900,
                  fontSize: 18,
                  color: const Color(0xFFDC2626),
                ),
              ),
            ],
          ),
          content: Text(
            'Sirine berbunyi dari perangkat ini untuk menarik perhatian orang di sekitar. '
            'Aplikasi tidak memberi tahu petugas dan tidak mengirim lokasi.',
            style: GoogleFonts.plusJakartaSans(fontSize: 13.5, color: AppColors.textSlate),
          ),
          actions: [
            ElevatedButton(
              onPressed: () {
                unawaited(AlertAudioService.instance.stopSiren());
                setState(() => _isSirenActive = false);
                Navigator.pop(ctx);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryDark,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: Text(
                'MATIKAN SIRINE',
                style: GoogleFonts.plusJakartaSans(color: Colors.white, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ).whenComplete(() {
        unawaited(AlertAudioService.instance.stopSiren());
        if (mounted && _isSirenActive) {
          setState(() => _isSirenActive = false);
        }
      });
    } else {
      unawaited(AlertAudioService.instance.stopSiren());
    }
  }

  void _callEmergency112() {
    HapticFeedback.mediumImpact();
    showSigapModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Kontak Darurat Kota Padang',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                color: AppColors.primaryDarkest,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Nomor kontak darurat. Untuk menghubungi, buka aplikasi telepon dan ketik '
              'nomor di bawah — aplikasi ini tidak melakukan panggilan otomatis.',
              style: GoogleFonts.plusJakartaSans(fontSize: 13, color: AppColors.textSlate),
            ),
            const SizedBox(height: 18),
            _buildContactTile(
              title: 'Panggilan Darurat Padang Siaga 112',
              number: '112 (Bebas Pulsa)',
              icon: Icons.phone_in_talk_rounded,
              isPrimary: true,
            ),
            const SizedBox(height: 10),
            _buildContactTile(
              title: 'PUSDALOPS BPBD Kota Padang',
              number: '(0751) 778775',
              icon: Icons.support_agent_rounded,
              isPrimary: false,
            ),
            const SizedBox(height: 10),
            _buildContactTile(
              title: 'Basarnas Kantor SAR Padang',
              number: '(0751) 484501',
              icon: Icons.health_and_safety_rounded,
              isPrimary: false,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContactTile({
    required String title,
    required String number,
    required IconData icon,
    required bool isPrimary,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: isPrimary ? const Color(0xFFFEE2E2) : AppColors.mintAccent.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isPrimary ? const Color(0xFFFCA5A5) : AppColors.borderLight,
        ),
      ),
      child: Row(
        children: [
          Icon(
            icon,
            color: isPrimary ? const Color(0xFFDC2626) : AppColors.primaryDark,
            size: 24,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primaryDarkest,
                  ),
                ),
                Text(
                  number,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    color: isPrimary ? const Color(0xFFDC2626) : AppColors.primary,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: isPrimary ? const Color(0xFFDC2626) : AppColors.primaryDark,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              'PANGGIL',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _onBottomNavTapped(int index) {
    if (index == _activeBottomNavIndex) return;
    HapticFeedback.selectionClick();
    setState(() => _activeBottomNavIndex = index);
  }

  /// Navigasi ke panduan evakuasi cerdas tsunami & shelter TES (FE-07).
  void _openEvacuationGuide() {
    HapticFeedback.heavyImpact();
    Navigator.of(context).push(
      SigapRoutes.slideRight(
        EvacuationGuideScreen(
          initialRemainingSeconds: _goldenTimeSecondsRemaining,
        ),
      ),
    );
  }

  /// Membuka layar Suar SOS Darurat offline (FE-09).
  ///
  /// Layar ini bekerja tanpa internet: BLE beacon, sirene akustik, dan strobo
  /// Morse dijalankan di perangkat sehingga tetap berguna saat jaringan seluler
  /// lumpuh pascagempa.
  void _openOfflineSosBeacon() {
    HapticFeedback.heavyImpact();
    Navigator.of(context).push(
      SigapRoutes.slideRight(const EmergencyBeaconScreen()),
    );
  }

  String _getInitials(String name) {
    final clean = name.trim();
    if (clean.isEmpty) return 'WP';
    final parts = clean.split(' ');
    if (parts.length > 1) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    return clean.substring(0, clean.length >= 2 ? 2 : 1).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final bool isEmergencyHomeVisual =
        _isEmergency && _activeBottomNavIndex == 0;

    return Scaffold(
      backgroundColor: isEmergencyHomeVisual
          ? const Color(0xFF450A0A) // Mode kontras tinggi waspada darurat
          : AppColors.backgroundCream,
      body: SafeArea(
        child: Column(
          children: [
            // Header Pengguna (Profil sederhana, TANPA jam statis) - DIAM/STATIS
            _buildHeader(isHighContrastEmergency: isEmergencyHomeVisual),

            // Area tengah (Body) berganti layar dengan animasi Fade-Through & State Preservation
            Expanded(
              child: FadeThroughIndexedStack(
                index: _activeBottomNavIndex,
                duration: const Duration(milliseconds: 240),
                children: [
                  // Tab 0: Beranda
                  _buildHomeBodyContent(),
                  // Tab 1: Peringatan (Embedded)
                  PeringatanScreen(
                    embedded: true,
                    showDemoControls: widget.showDemoControls,
                  ),
                  // Tab 2: Peta Siaga (Embedded)
                  const PetaScreen(embedded: true),
                  // Tab 3: Keluarga (Embedded)
                  const KeluargaScreen(embedded: true),
                ],
              ),
            ),
          ],
        ),
      ),

      // 4. BOTTOM NAVIGATION BAR - DIAM/STATIS
      bottomNavigationBar: _buildBottomNavigationBar(),
    );
  }

  // Konten Scrollable Beranda (Tab 0)
  Widget _buildHomeBodyContent() {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 0. Pita simulasi: wajib terlihat agar darurat buatan tidak
          //    disalahartikan sebagai peringatan BMKG.
          if (_isEmergency && _isSimulated) ...[
            _buildSimulationBanner(),
            const SizedBox(height: 12),
          ],

          // Dalam kondisi normal, SIGAP-Vision (fitur utama) tampil paling atas.
          // Saat darurat aktif, peringatan & countdown tetap diprioritaskan.
          if (!_isEmergency) ...[
            const SigapVisionHomeCard(),
            const SizedBox(height: 16),
          ],

          // 1. KARTU STATUS UTAMA (Dynamic State UI)
          _buildMainStatusCard(),

          // 1b. BANNER INFORMASI BERMANFAAT & EDUKASI SIAGA (Mode Aman)
          if (!_isEmergency) ...[
            const SizedBox(height: 12),
            _buildSafeEducationBanner(),
          ],

          // 1c. MODE DARURAT: GOLDEN TIME COUNTDOWN & 2 TOMBOL DARURAT RAKSASA (FE-06)
          if (_isEmergency) ...[
            if (_hasTsunamiWarning) ...[
              const SizedBox(height: 14),
              _buildGoldenTimeCountdownCard(),
            ],
            const SizedBox(height: 14),
            _buildEmergencyGiantButtons(),
          ],

          const SizedBox(height: 16),

          // 2. GRID 2x2 TINDAKAN CEPAT (Quick Actions)
          _buildQuickActionsGrid(),

          if (_isEmergency) ...[
            const SizedBox(height: 16),
            // 2b. AKSES SIGAP-VISION — PINDAI KERUSAKAN BANGUNAN
            const SigapVisionHomeCard(),
          ],

          const SizedBox(height: 16),

          // 3. RINGKASAN KELUARGA (Pintasan ke tab Keluarga)
          _buildFamilyCircleSection(),

          const SizedBox(height: 20),
        ],
      ),
    );
  }

  String _getHeaderTitle() {
    switch (_activeBottomNavIndex) {
      case 1:
        return 'Peringatan Bencana';
      case 2:
        return 'Peta Siaga & Evakuasi';
      case 3:
        return 'Pantauan Keluarga';
      case 0:
      default:
        return 'Halo, $_displayUserName';
    }
  }

  String _getHeaderSubtitle() {
    switch (_activeBottomNavIndex) {
      case 1:
        return 'Pusat Info & Peringatan Dini BMKG';
      case 2:
        return 'Kota Padang, Sumbar';
      case 3:
        return 'Lingkaran Siaga Padang';
      case 0:
      default:
        // Tampilkan kapan data gempa terakhir tersinkron, agar pengguna tahu
        // status ini boleh dipercaya. Tanpa data, jangan mengklaim "aman".
        final updated = _alertStatus?.sourceUpdatedAt;
        if (updated == null) return 'Kota Padang, Sumbar';
        final local = updated.toLocal();
        final hh = local.hour.toString().padLeft(2, '0');
        final mm = local.minute.toString().padLeft(2, '0');
        return 'Padang · data BMKG $hh:$mm WIB';
    }
  }

  // ==========================================
  // HEADER PENGGUNA (Tanpa Jam Statis)
  // ==========================================
  Widget _buildHeader({bool isHighContrastEmergency = false}) {
    final headerBg = isHighContrastEmergency
        ? const Color(0xFF7F1D1D)
        : AppColors.backgroundCream;
    final headerBorder = isHighContrastEmergency
        ? const Color(0xFFEF4444).withValues(alpha: 0.55)
        : AppColors.borderLight.withValues(alpha: 0.6);
    final titleColor =
        isHighContrastEmergency ? Colors.white : AppColors.primaryDarkest;
    final subtitleColor = isHighContrastEmergency
        ? const Color(0xFFFECACA)
        : AppColors.textSlate;
    final iconColor =
        isHighContrastEmergency ? Colors.white : AppColors.primaryDark;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      decoration: BoxDecoration(
        color: headerBg,
        border: Border(
          bottom: BorderSide(
            color: headerBorder,
            width: 1,
          ),
        ),
      ),
      child: Row(
        children: [
          // Avatar Pengguna
          Tooltip(
            message: 'Buka profil',
            child: GestureDetector(
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => const ProfileScreen()),
                );
              },
              child: CircleAvatar(
                radius: 21,
                backgroundColor: isHighContrastEmergency
                    ? const Color(0xFFDC2626)
                    : AppColors.primaryDark,
                child: _userPhotoUrl.isNotEmpty
                    ? ClipOval(
                        child: Image.network(
                          _userPhotoUrl,
                          width: 42,
                          height: 42,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Text(
                            _getInitials(_displayUserName),
                            style: GoogleFonts.plusJakartaSans(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      )
                    : Text(
                        _getInitials(_displayUserName),
                        style: GoogleFonts.plusJakartaSans(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                        ),
                      ),
              ),
            ),
          ),
          const SizedBox(width: 12),

          // Teks Profil Sederhana: "Halo, [Nama User]" atau "Halo, Warga Padang"
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _getHeaderTitle(),
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: titleColor,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Icon(
                      Icons.location_on_rounded,
                      size: 13,
                      color: isHighContrastEmergency
                          ? const Color(0xFFFCA5A5)
                          : AppColors.primary,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      _getHeaderSubtitle(),
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: subtitleColor,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Pill Toggle Mode Simulasi hanya muncul pada build demo; di build
          // rilis dihilangkan agar header tidak menampilkan pill mengambang.
          if (widget.showDemoControls) ...[
            Tooltip(
              message: 'Uji mode darurat (simulasi pameran)',
              child: GestureDetector(
                onTap: _toggleEmergencyState,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: _isEmergency ? const Color(0xFFFEE2E2) : AppColors.mintAccent,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: _isEmergency ? const Color(0xFFEF4444) : const Color(0xFFB7DAC4),
                      width: 1.2,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: _isEmergency ? const Color(0xFFDC2626) : const Color(0xFF15803D),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _isEmergency ? 'Mode: Simulasi' : 'Beranda',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: _isEmergency ? const Color(0xFF991B1B) : const Color(0xFF065F46),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],

          // Pengaturan Icon
          if (_activeBottomNavIndex == 0)
            IconButton(
              tooltip: 'Notifikasi bencana',
              icon: Icon(Icons.notifications_outlined, color: iconColor),
              onPressed: () => _onBottomNavTapped(1),
            ),
          IconButton(
            tooltip: 'Buka pengaturan',
            icon: Icon(Icons.settings_outlined, color: iconColor, size: 22),
            onPressed: () {
              Navigator.push(
                context,
                SigapRoutes.slideRight(const PengaturanScreen()),
              );
            },
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // 1. KARTU STATUS UTAMA (Dynamic State UI)
  // ==========================================
  Widget _buildMainStatusCard() {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 350),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: child,
      ),
      child: _isEmergency
          ? _buildEmergencyStatusCard()
          : _buildSafeStatusCard(),
    );
  }

  /// Kartu status normal: menampilkan prakiraan cuaca BMKG dengan tata letak selaras.
  Widget _buildSafeStatusCard() => FutureBuilder<dynamic>(
    future: _weather,
    builder: (context, snapshot) {
      final d = snapshot.data;
      final isWaiting = snapshot.connectionState == ConnectionState.waiting;
      final hasData = d is Map;
      final desc = hasData ? (d['description']?.toString() ?? '') : '';

      return Container(
        key: const ValueKey('safe_weather_card'),
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.borderLight),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.mintAccent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    hasData ? _weatherIcon(desc) : Icons.wb_cloudy_rounded,
                    color: AppColors.primaryDark,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Prakiraan cuaca · BMKG',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primaryDarkest,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        hasData
                            ? _formatWeatherLocation(d)
                            : 'Kota Padang',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textSlate,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Ganti wilayah cuaca',
                  onPressed: _pickWeatherArea,
                  icon: const Icon(
                    Icons.edit_location_alt_outlined,
                    color: AppColors.primaryDark,
                    size: 20,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
                IconButton(
                  tooltip: 'Muat ulang prakiraan cuaca',
                  onPressed: isWaiting ? null : _reloadWeather,
                  icon: const Icon(
                    Icons.refresh_rounded,
                    color: AppColors.primaryDark,
                    size: 20,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (isWaiting)
              Row(
                children: [
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.primaryDark,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Memuat prakiraan…',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12.5,
                      color: AppColors.textSlate,
                    ),
                  ),
                ],
              )
            else if (hasData) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    '${d['temperature']}°C',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 28,
                      fontWeight: FontWeight.w900,
                      color: AppColors.primaryDarkest,
                      height: 1.0,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      desc,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _buildWeatherChip(
                    Icons.water_drop_outlined,
                    'Kelembapan ${d['humidity']}%',
                  ),
                  _buildWeatherChip(
                    Icons.air_rounded,
                    'Angin ${d['wind']} km/jam',
                  ),
                ],
              ),
            ] else
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Prakiraan belum tersedia.',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12.5,
                        color: AppColors.textSlate,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _reloadWeather,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.primaryDark,
                      visualDensity: VisualDensity.compact,
                    ),
                    child: Text(
                      'Coba lagi',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
      );
    },
  );

  Widget _buildWeatherChip(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.mintSurface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppColors.primaryDark),
          const SizedBox(width: 5),
          Text(
            label,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: AppColors.primaryDarkest,
            ),
          ),
        ],
      ),
    );
  }

  /// Pita penanda bahwa mode darurat berasal dari simulasi lokal.
  Widget _buildSimulationBanner() {
    return Semantics(
      container: true,
      label: AppFlags.simulationBannerText,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFFFEF3C7),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFF59E0B), width: 1.2),
        ),
        child: Row(
          children: [
            const Icon(Icons.science_outlined,
                size: 16, color: Color(0xFF92400E)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                AppFlags.simulationBannerText,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF92400E),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Kartu info siaga di bawah kartu cuaca: akses cepat ke Peta Siaga & tips siaga.
  Widget _buildSafeEducationBanner() {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.mintSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => _onBottomNavTapped(2),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: AppColors.mintAccent,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.map_outlined,
                        size: 18,
                        color: AppColors.primaryDark,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Lokasi evakuasi & rumah sakit dapat dilihat di Peta Siaga.',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primaryDarkest,
                        ),
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: AppColors.textSlate,
                    ),
                  ],
                ),
              ),
            ),
          ),
          const Divider(height: 1, indent: 56, color: AppColors.borderLight),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: AppColors.mintAccent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.tips_and_updates_outlined,
                    size: 18,
                    color: AppColors.primaryDark,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Tips Siaga: Pastikan powerbank Anda terisi penuh saat musim hujan.',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textSlate,
                      height: 1.3,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // STATE DARURAT (Ada Bencana)
  Widget _buildEmergencyStatusCard() {
    return Container(
      key: const ValueKey('emergency_card'),
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2), // Merah / Oranye Muda
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFEF4444), width: 2),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFEF4444).withValues(alpha: 0.2),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Peringatan Dini
          Row(
            children: [
              ScaleTransition(
                scale: _pulseAnimation,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFDC2626),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.warning_rounded, color: Colors.white, size: 14),
                      const SizedBox(width: 5),
                      Text(
                        'PERINGATAN DARURAT AKTIF',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // Teks Judul Tegas: judul peringatan dari server (BMKG/BPBD), atau
          // judul [SIMULASI] saat mode darurat dipicu tombol demo.
          Text(
            _emergencyHeadline(),
            style: GoogleFonts.plusJakartaSans(
              fontSize: 22,
              fontWeight: FontWeight.w900,
              color: const Color(0xFF991B1B),
              height: 1.2,
            ),
          ),

          const SizedBox(height: 6),

          // Info Wajib: jarak & kedalaman sesuai data server. Jarak dari lokasi
          // pengguna tidak ditampilkan karena aplikasi tidak menghitungnya.
          Row(
            children: [
              const Icon(
                Icons.near_me_rounded,
                size: 16,
                color: Color(0xFFDC2626),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  _emergencyVicinityLine(),
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFFDC2626),
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // WAJIB ADA DI KARTU DARURAT: Badge besar penanda tsunami
          // ("🚨 BERPOTENSI TSUNAMI" atau "✅ TIDAK BERPOTENSI TSUNAMI").
          // Hanya simulasi yang boleh membaliknya; saat darurat asli badge
          // mengikuti data BMKG agar warga tidak salah membaca.
          Tooltip(
            message: widget.showDemoControls
                ? 'Ubah status potensi tsunami (simulasi pameran)'
                : 'Status potensi tsunami dari peringatan BMKG',
            child: GestureDetector(
              onTap: widget.showDemoControls ? _toggleTsunamiWarning : null,
              child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
              decoration: BoxDecoration(
                color: _hasTsunamiWarning ? const Color(0xFFDC2626) : const Color(0xFF15803D),
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: (_hasTsunamiWarning
                            ? const Color(0xFFDC2626)
                            : const Color(0xFF15803D))
                        .withValues(alpha: 0.3),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      _hasTsunamiWarning
                          ? '🚨 BERPOTENSI TSUNAMI'
                          : '✅ TIDAK BERPOTENSI TSUNAMI',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                  if (widget.showDemoControls) ...[
                    const SizedBox(width: 8),
                    Icon(
                      Icons.touch_app_outlined,
                      size: 16,
                      color: Colors.white.withValues(alpha: 0.8),
                    ),
                  ],
                ],
              ),
            ),
            ),
          ),

          const SizedBox(height: 12),

          // Format Bullet/Poin Ringkas (Jangan pakai paragraf panjang)
          _buildBulletPoint(
            _isSimulated || _currentAlert == null
                ? 'Episentrum: simulasi pameran (data contoh)'
                : 'Episentrum: ${_currentAlert!.affectedArea}'
                    '${_currentAlert!.depthKm != null ? ' (Kedalaman ${_currentAlert!.depthKm} km)' : ''}',
          ),
          const SizedBox(height: 4),
          _buildBulletPoint('Arahan: Segera jauhi pesisir pantai & muara Batang Arau'),
          const SizedBox(height: 4),
          _buildBulletPoint('Evakuasi: Menuju Zona Hijau (>15 mdpl) atau TES Shelter terdekat'),
        ],
      ),
    );
  }

  Widget _buildBulletPoint(String text) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 6, right: 8),
          child: Icon(Icons.circle, size: 6, color: Color(0xFF991B1B)),
        ),
        Expanded(
          child: Text(
            text,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF7F1D1D),
              height: 1.35,
            ),
          ),
        ),
      ],
    );
  }

  // ==========================================
  // 1c. GOLDEN TIME COUNTDOWN & TOMBOL DARURAT RAKSASA (FE-06)
  // ==========================================
  Widget _buildGoldenTimeCountdownCard() {
    return Container(
      key: const ValueKey('golden_time_countdown_card'),
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF991B1B),
            Color(0xFFC2410C),
          ],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: const Color(0xFFFCA5A5),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.timer_outlined,
                  color: Colors.white,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'GOLDEN TIME EVAKUASI TSUNAMI',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        color: const Color(0xFFFEE2E2),
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Segera menjauh dari pesisir Kota Padang',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.35),
                  ),
                ),
                child: Text(
                  _formatGoldenTime(_goldenTimeSecondsRemaining),
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                    letterSpacing: 1.0,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.22),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              HomeScreen.goldenTimeDisclaimerText,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: const Color(0xFFFEF3C7),
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmergencyGiantButtons() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Tombol Darurat Raksasa 1: PANDUAN EVAKUASI KE SHELTER TES
        SizedBox(
          width: double.infinity,
          height: 58,
          child: ElevatedButton.icon(
            onPressed: _openEvacuationGuide,
            icon: const Icon(Icons.directions_run_rounded, size: 24),
            label: Text(
              'PANDUAN EVAKUASI KE SHELTER TES',
              textAlign: TextAlign.center,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 14,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.3,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF15803D),
              foregroundColor: Colors.white,
              elevation: 3,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(
                  color: Colors.white.withValues(alpha: 0.4),
                  width: 1.2,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Tombol Darurat Raksasa 2: AKTIFKAN SUAR SOS OFFLINE
        SizedBox(
          width: double.infinity,
          height: 58,
          child: ElevatedButton.icon(
            onPressed: _openOfflineSosBeacon,
            icon: const Icon(Icons.sensors_rounded, size: 24),
            label: Text(
              'AKTIFKAN SUAR SOS OFFLINE',
              textAlign: TextAlign.center,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 14,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.3,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEA580C),
              foregroundColor: Colors.white,
              elevation: 3,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(
                  color: Colors.white.withValues(alpha: 0.4),
                  width: 1.2,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ==========================================
  // 2. GRID 2x2 TINDAKAN CEPAT (Quick Actions)
  // ==========================================
  Widget _buildQuickActionsGrid() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Tindakan Cepat Darurat',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: _isEmergency ? Colors.white : AppColors.primaryDarkest,
          ),
        ),
        const SizedBox(height: 10),

        // Baris 1: Tombol 1 (Merah Tegas) & Tombol 2 (Hijau Tegas)
        Row(
          children: [
            Expanded(
              child: _buildActionButton(
                label: 'Butuh bantuan: pilih grup',
                icon: Icons.sos_rounded,
                backgroundColor: const Color(0xFFDC2626),
                textColor: Colors.white,
                borderColor: Colors.transparent,
                onTap: () => _onBottomNavTapped(3),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildActionButton(
                label: 'Laporkan aman ke grup',
                icon: Icons.verified_user_rounded,
                backgroundColor: const Color(0xFF15803D),
                textColor: Colors.white,
                borderColor: Colors.transparent,
                onTap: () => _onBottomNavTapped(3),
              ),
            ),
          ],
        ),

        const SizedBox(height: 12),

        // Baris 2: Tombol 3 (Sirine SOS) & Tombol 4 (Darurat 112)
        Row(
          children: [
            Expanded(
              child: _buildActionButton(
                label: '🔊 SIRINE SOS',
                backgroundColor: Colors.white,
                textColor: AppColors.primaryDark,
                borderColor: AppColors.borderLight,
                onTap: _triggerSiren,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildActionButton(
                label: '📞 DARURAT 112',
                backgroundColor: Colors.white,
                textColor: AppColors.primaryDark,
                borderColor: AppColors.borderLight,
                onTap: _callEmergency112,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildActionButton({
    required String label,
    IconData? icon,
    required Color backgroundColor,
    required Color textColor,
    required Color borderColor,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          height: 68,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: backgroundColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor, width: 1.2),
            boxShadow: [
              BoxShadow(
                color: (backgroundColor == Colors.white
                        ? Colors.black
                        : backgroundColor)
                    .withValues(alpha: 0.08),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Center(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, color: textColor, size: 20),
                  const SizedBox(width: 7),
                ],
                Flexible(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: textColor,
                      height: 1.25,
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

  // ==========================================
  // 3. RINGKASAN KELUARGA (Pintasan ke Tab Keluarga)
  // ==========================================
  /// Kartu ringkas di Beranda agar kelola grup & undangan tetap terpusat di tab Keluarga.
  Widget _buildFamilyCircleSection() {
    return Tooltip(
      message: 'Buka tab Keluarga',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _onBottomNavTapped(3),
          borderRadius: BorderRadius.circular(18),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.borderLight),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppColors.mintAccent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.family_restroom_rounded,
                    color: AppColors.primaryDark,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Lingkaran Keluarga',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primaryDarkest,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Pantau status keselamatan anggota & kelola grup siaga di tab Keluarga.',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          color: AppColors.textSlate,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.textSlate,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBottomNavigationBar() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(
          top: BorderSide(
            color: AppColors.borderLight.withValues(alpha: 0.8),
            width: 1,
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: BottomNavigationBar(
        currentIndex: _activeBottomNavIndex,
        onTap: _onBottomNavTapped,
        type: BottomNavigationBarType.fixed,
        backgroundColor: Colors.white,
        selectedItemColor: AppColors.primaryDark,
        unselectedItemColor: AppColors.textSlate,
        selectedLabelStyle: GoogleFonts.plusJakartaSans(
          fontSize: 12,
          fontWeight: FontWeight.w800,
        ),
        unselectedLabelStyle: GoogleFonts.plusJakartaSans(
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
        elevation: 0,
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.home_filled),
            activeIcon: Icon(Icons.home_rounded),
            label: 'Beranda',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.warning_amber_rounded),
            activeIcon: Icon(Icons.warning_rounded),
            label: 'Peringatan',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.map_outlined),
            activeIcon: Icon(Icons.map_rounded),
            label: 'Peta Siaga',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.family_restroom_outlined),
            activeIcon: Icon(Icons.family_restroom_rounded),
            label: 'Keluarga',
          ),
        ],
      ),
    );
  }
}

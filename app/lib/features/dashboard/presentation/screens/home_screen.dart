import 'package:sigap/core/network/api_client.dart';
import 'package:sigap/features/family/presentation/widgets/family_invite_panel.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:sigap/core/config/app_flags.dart';
import 'package:sigap/core/navigation/sigap_transitions.dart';
import 'package:sigap/core/theme/app_colors.dart';
import 'package:sigap/features/alerts/data/alert_repository.dart';
import 'package:sigap/features/alerts/presentation/screens/peringatan_screen.dart';
import 'package:sigap/features/emergency/presentation/screens/emergency_beacon_screen.dart';
import 'package:sigap/features/evacuation/presentation/screens/evacuation_guide_screen.dart';
import 'package:sigap/features/family/presentation/screens/keluarga_screen.dart';
import 'package:sigap/features/map/presentation/screens/peta_screen.dart';
import 'package:sigap/features/settings/presentation/screens/pengaturan_screen.dart';
import 'package:sigap/features/profile/presentation/screens/profile_screen.dart';
import 'package:sigap/features/vision/presentation/widgets/sigap_vision_home_card.dart';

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

  const HomeScreen({
    super.key,
    this.userName = 'Warga Padang',
    this.initialTsunamiWarning = true,
    this.initialEmergencyState = false,
    this.initialTab = 0,
    this.showDemoControls = AppFlags.enableDemoControls,
    this.alertRepository,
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
  bool _isSpeakingTts = false;
  bool _isSirenActive = false;
  /// Prakiraan cuaca Beranda; gagal jaringan menghasilkan null, bukan crash.
  late final _weather = ApiClient()
      .get('/api/weather/', requiresAuth: false)
      .catchError((Object e) {
    debugPrint('Gagal memuat cuaca: $e');
    return null;
  });
  Timer? _ttsSimulationTimer;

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
    _goldenTimeTimer?.cancel();
    _goldenTimeTimer = null;
    _alertStatusTimer?.cancel();
    _alertStatusTimer = null;
    _ttsSimulationTimer?.cancel();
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
        _isSpeakingTts = false;
        _ttsSimulationTimer?.cancel();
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
        _isSpeakingTts = false;
        _isSirenActive = false;
        _ttsSimulationTimer?.cancel();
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

  /// Naskah "Bacakan" dari data peringatan asli (atau penanda simulasi).
  String _ttsAlertText() {
    final alert = _currentAlert;
    final sumber = _isSimulated || alert == null
        ? 'Peringatan simulasi, bukan peringatan BMKG.'
        : 'Peringatan ${alert.sourceName ?? 'BMKG'}: ${alert.title}, '
            '${alert.affectedArea}.';
    final tsunami = _hasTsunamiWarning
        ? 'Berpotensi tsunami. Segera jauhi pantai!'
        : 'Tidak berpotensi tsunami.';
    return '🔊 "$sumber $tsunami"';
  }

  void _toggleTsunamiWarning() {
    HapticFeedback.lightImpact();
    setState(() {
      _hasTsunamiWarning = !_hasTsunamiWarning;
    });
    _syncGoldenTimeTimer(resetDuration: _hasTsunamiWarning);
  }

  void _toggleSpeakAlert() {
    HapticFeedback.mediumImpact();
    setState(() {
      _isSpeakingTts = !_isSpeakingTts;
    });

    if (_isSpeakingTts) {
      _ttsSimulationTimer?.cancel();
      _ttsSimulationTimer = Timer(const Duration(seconds: 6), () {
        if (mounted) {
          setState(() {
            _isSpeakingTts = false;
          });
        }
      });

      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: const Color(0xFF991B1B),
          content: Row(
            children: [
              const Icon(Icons.volume_up_rounded, color: Colors.white, size: 24),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  _ttsAlertText(),
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
          duration: const Duration(seconds: 6),
        ),
      );
    } else {
      _ttsSimulationTimer?.cancel();
      ScaffoldMessenger.of(context).clearSnackBars();
    }
  }

  void _triggerSiren() {
    HapticFeedback.heavyImpact();
    setState(() {
      _isSirenActive = !_isSirenActive;
    });

    if (_isSirenActive) {
      showDialog(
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
      );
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

          const SizedBox(height: 18),

          // 2. GRID 2x2 TINDAKAN CEPAT (Quick Actions)
          _buildQuickActionsGrid(),

          const SizedBox(height: 18),

          // 2b. AKSES SIGAP-VISION — PINDAI KERUSAKAN BANGUNAN
          const SigapVisionHomeCard(),

          const SizedBox(height: 22),

          // 3. RINGKASAN KELUARGA (Family Circle)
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
        return 'Halo, ${widget.userName}';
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
          GestureDetector(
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
              child: Text(
                _getInitials(widget.userName),
                style: GoogleFonts.plusJakartaSans(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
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

          // Pill Toggle State Management (Kondisi Aman vs Kondisi Darurat).
          // Hanya bisa diketuk pada build demo; di build lain ini indikator
          // status biasa agar tidak ada pemicu gempa palsu bagi pengguna umum.
          Tooltip(
            message: widget.showDemoControls
                ? 'Uji mode darurat (simulasi pameran)'
                : (_isEmergency
                    ? 'Status darurat sedang aktif'
                    : 'Status Kota Padang saat ini'),
            child: GestureDetector(
              onTap: widget.showDemoControls ? _toggleEmergencyState : null,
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
                    _isEmergency
                        ? (widget.showDemoControls
                            ? 'Mode: Simulasi'
                            : 'Mode: Darurat')
                        : 'Beranda',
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

  // STATE AMAN (Kondisi Normal)
  Widget _buildSafeStatusCard() => FutureBuilder<dynamic>(
    future: _weather,
    builder: (context, snapshot) {
      final d = snapshot.data;
      return Card(child: ListTile(title: const Text('Prakiraan cuaca · BMKG'),
        subtitle: Text(d is Map ? '${d['area']} · ${d['time']} (WIB)\n${d['description']} · ${d['temperature']} °C · Kelembapan ${d['humidity']}% · Angin ${d['wind']} km/jam' : snapshot.connectionState == ConnectionState.waiting ? 'Memuat prakiraan…' : 'Prakiraan belum tersedia.')));
    });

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

  Widget _buildSafeEducationBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.mintAccent.withValues(alpha: 0.35), // hijau sangat pudar (transparan)
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFFC2DFCD).withValues(alpha: 0.8), // border tipis
          width: 1,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Baris 1 (Lokasi Evakuasi): arahkan ke peta, bukan klaim jarak statis.
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const Text('📍', style: TextStyle(fontSize: 14)),
              const SizedBox(width: 8),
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
            ],
          ),
          const SizedBox(height: 5),

          // Baris 2 (Tips Edukasi): 💡 Tips Siaga: Pastikan powerbank Anda terisi penuh saat musim hujan.
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const Text('💡', style: TextStyle(fontSize: 14)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Tips Siaga: Pastikan powerbank Anda terisi penuh saat musim hujan.',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textSlate,
                    height: 1.25,
                  ),
                ),
              ),
            ],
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
          // Header: Peringatan Dini + Speaker Tombol (🔊 Bacakan) di sudut kartu
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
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

              // Ikon tombol Speaker (🔊 Bacakan) di sudut kartu
              InkWell(
                onTap: _toggleSpeakAlert,
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: _isSpeakingTts ? const Color(0xFFDC2626) : Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFFDC2626), width: 1.2),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.06),
                        blurRadius: 4,
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _isSpeakingTts ? Icons.volume_up_rounded : Icons.volume_up_outlined,
                        color: _isSpeakingTts ? Colors.white : const Color(0xFFDC2626),
                        size: 15,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '🔊 Bacakan',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: _isSpeakingTts ? Colors.white : const Color(0xFFDC2626),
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
                  const SizedBox(width: 8),
                  Icon(
                    Icons.touch_app_outlined,
                    size: 16,
                    color: Colors.white.withValues(alpha: 0.8),
                  ),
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
            // Tombol 1: "🚨 BUTUH BANTUAN (SOS)" (Merah Tegas, teks tidak terpotong)
            Expanded(
              child: _buildActionButton(
                label: 'Butuh bantuan: pilih grup',
                backgroundColor: const Color(0xFFDC2626), // Merah Tegas
                textColor: Colors.white,
                borderColor: Colors.transparent,
                onTap: () => _onBottomNavTapped(3),
              ),
            ),
            const SizedBox(width: 12),

            // Tombol 2: "✅ SAYA AMAN" (Hijau Tegas)
            Expanded(
              child: _buildActionButton(
                label: 'Laporkan aman ke grup',
                backgroundColor: const Color(0xFF15803D), // Hijau Tegas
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
            // Tombol 3: "🔊 SIRINE SOS" (Ikon speaker/peluit, outline)
            Expanded(
              child: _buildActionButton(
                label: '🔊 SIRINE SOS',
                icon: Icons.campaign_rounded,
                backgroundColor: Colors.white,
                textColor: AppColors.primaryDark,
                borderColor: AppColors.borderLight,
                onTap: _triggerSiren,
              ),
            ),
            const SizedBox(width: 12),

            // Tombol 4: "📞 DARURAT 112" (Ikon telepon, outline)
            Expanded(
              child: _buildActionButton(
                label: '📞 DARURAT 112',
                icon: Icons.phone_in_talk_rounded,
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
          height: 72,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: backgroundColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor, width: 1.5),
            boxShadow: [
              BoxShadow(
                color: (backgroundColor == Colors.white
                        ? Colors.black
                        : backgroundColor)
                    .withValues(alpha: 0.12),
                blurRadius: 6,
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
                  Icon(icon, color: textColor, size: 22),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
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
  // 3. RINGKASAN KELUARGA (Family Circle)
  // ==========================================
  Widget _buildFamilyCircleSection() => const FamilyInvitePanel();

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

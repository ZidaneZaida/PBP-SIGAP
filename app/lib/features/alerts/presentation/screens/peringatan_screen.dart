import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:sigap/core/config/app_flags.dart';
import 'package:sigap/core/navigation/sigap_transitions.dart';
import 'package:sigap/core/theme/app_colors.dart';
import 'package:sigap/features/alerts/data/alert_repository.dart';
import 'package:sigap/features/dashboard/presentation/screens/home_screen.dart';
import 'package:sigap/features/family/presentation/screens/keluarga_screen.dart';
import 'package:sigap/features/map/presentation/screens/peta_screen.dart';
import 'package:sigap/features/settings/presentation/screens/pengaturan_screen.dart';
import 'package:sigap/features/profile/presentation/screens/profile_screen.dart';
import 'package:sigap/widgets/buku_saku_sheet.dart';

/// Screen Utama Tab Peringatan (PeringatanScreen) SIGAP Kota Padang.
///
/// Fitur:
/// - Sticky Header (Profil & Status) & Sticky Bottom Navigation Bar (Tab Peringatan Aktif).
/// - TabBar Melintang: "🚨 Info Bencana" (Default) & "📖 Buku Saku".
/// - Tab 1 (Info Bencana): Responsif 2 state dinamis (Kondisi Aman vs Kondisi Darurat).
/// - Tab 2 (Buku Saku): Panduan edukasi offline (Gempa, Tsunami, Banjir, Tas Siaga).
class PeringatanScreen extends StatefulWidget {
  final VoidCallback? onNavigateToDashboard;
  final VoidCallback? onNavigateToFamily;
  final VoidCallback? onNavigateToMap;
  final Function(int)? onTabSelected;
  final bool initialEmergencyState;
  final bool embedded;

  /// Sumber data peringatan. Null berarti memakai `AlertRepository.instance`;
  /// dapat diisi tiruan saat pengujian widget.
  final AlertRepository? alertRepository;

  /// Menampilkan kontrol simulasi darurat (switcher header dan tombol
  /// "Simulasikan Peringatan Darurat").
  ///
  /// Default mengikuti [AppFlags.enableDemoControls] agar build produksi tidak
  /// punya pemicu peringatan palsu. Parameter eksplisit dipakai oleh tes.
  final bool showDemoControls;

  const PeringatanScreen({
    super.key,
    this.onNavigateToDashboard,
    this.onNavigateToFamily,
    this.onNavigateToMap,
    this.onTabSelected,
    this.initialEmergencyState = false,
    this.embedded = false,
    this.alertRepository,
    this.showDemoControls = AppFlags.enableDemoControls,
  });

  @override
  State<PeringatanScreen> createState() => _PeringatanScreenState();
}

class _PeringatanScreenState extends State<PeringatanScreen> {
  final int _activeBottomNavIndex = 1; // 1: Peringatan (Aktif)

  // Tab Melintang: 0 = "🚨 Info Bencana", 1 = "📖 Buku Saku"
  int _selectedTabIndex = 0;

  // Dynamic State: Kondisi Aman vs Kondisi Darurat
  late bool _isEmergency;

  // Status TTS sudah tidak dipakai: kartu peringatan kini berasal dari server,
  // bukan animasi statis.

  /// Sumber data peringatan; bisa diganti saat pengujian widget.
  late final AlertRepository _alertRepository;

  /// Hasil pemuatan peringatan; null selama belum selesai dimuat.
  AlertFeed? _alertFeed;
  bool _isLoadingAlerts = true;
  bool _showHistory = true;

  @override
  void initState() {
    super.initState();
    _alertRepository = widget.alertRepository ?? AlertRepository.instance;
    _isEmergency = widget.initialEmergencyState;
    _loadAlerts();
  }

  /// Memuat peringatan aktif + riwayat 30 hari dari server.
  ///
  /// Kegagalan jaringan tidak dikosongkan: [_alertFeed] tetap
  /// `available == false` agar UI menampilkan "belum dapat diperbarui",
  /// bukan "kondisi aman".
  Future<void> _loadAlerts() async {
    if (mounted) {
      setState(() {
        _isLoadingAlerts = true;
      });
    }
    final feed = await _alertRepository.fetchFeed();
    if (!mounted) return;
    setState(() {
      _alertFeed = feed;
      _isLoadingAlerts = false;
    });
  }

  @override
  void dispose() {
    super.dispose();
  }

  void _toggleEmergencyMode() {
    HapticFeedback.mediumImpact();
    setState(() {
      _isEmergency = !_isEmergency;
    });

    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _isEmergency
              ? '🚨 Beralih ke KONDISI DARURAT: Menampilkan Kartu Peringatan Aktif Padang'
              : '🟢 Beralih ke KONDISI AMAN: Kota Padang Aman Terkendali',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
        ),
        backgroundColor: _isEmergency ? const Color(0xFFDC2626) : const Color(0xFF15803D),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _onBottomNavTapped(int index) {
    if (index == _activeBottomNavIndex) return;

    if (index == 0) {
      if (widget.onNavigateToDashboard != null) {
        widget.onNavigateToDashboard!();
      } else {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (context) => const HomeScreen()),
        );
      }
    } else if (index == 2) {
      if (widget.onNavigateToMap != null) {
        widget.onNavigateToMap!();
      } else {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (context) => const PetaScreen()),
        );
      }
    } else if (index == 3) {
      if (widget.onNavigateToFamily != null) {
        widget.onNavigateToFamily!();
      } else {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (context) => const KeluargaScreen()),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bodyContent = Column(
      children: [
        if (!widget.embedded) _buildFixedHeader(),

        // NAVIGASI TABBAR MELINTANG: "🚨 Info Bencana" & "📖 Buku Saku"
        _buildStickyTabBar(),

        // KONTEN HALAMAN (BODY)
        Expanded(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: _selectedTabIndex == 0
                ? _buildInfoBencanaBody()
                : _buildBukuSakuBody(),
          ),
        ),
      ],
    );

    if (widget.embedded) {
      return bodyContent;
    }

    return Scaffold(
      backgroundColor: AppColors.backgroundCream,
      body: SafeArea(
        child: bodyContent,
      ),

      // ATURAN GLOBAL 2: FIXED / STICKY BOTTOM NAVIGATION BAR (Tab Peringatan Aktif)
      bottomNavigationBar: _buildBottomNavigationBar(),
    );
  }

  // ==========================================
  // ATURAN GLOBAL: FIXED / STICKY HEADER
  // ==========================================
  Widget _buildFixedHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.backgroundCream,
        border: Border(
          bottom: BorderSide(
            color: AppColors.borderLight.withValues(alpha: 0.7),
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
              radius: 20,
              backgroundColor: AppColors.primaryDark,
              child: const Icon(Icons.notifications_active_rounded, color: Colors.white, size: 20),
            ),
          ),
          const SizedBox(width: 12),

          // Judul Header Sederhana
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Peringatan Bencana',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primaryDarkest,
                  ),
                ),
                Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: _isEmergency ? const Color(0xFFEF4444) : const Color(0xFF10B981),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      _isEmergency ? 'Peringatan Darurat Aktif' : 'BMKG & BPBD Padang · Siaga',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textSlate,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Switcher Kondisi Dinamis (Mode Aman <-> Simulasi Darurat).
          // Hanya untuk build demo; di build produksi tidak boleh ada tombol
          // yang bisa memicu tampilan darurat palsu.
          if (widget.showDemoControls)
            Tooltip(
              message: 'Ubah tampilan mode darurat (simulasi pameran)',
              child: GestureDetector(
                onTap: _toggleEmergencyMode,
                child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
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
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: _isEmergency ? const Color(0xFFDC2626) : const Color(0xFF15803D),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    _isEmergency ? 'Mode: Simulasi' : 'Mode: Aman',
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

          const SizedBox(width: 6),

          // Tombol Pengaturan
          IconButton(
            tooltip: 'Buka pengaturan',
            icon: const Icon(Icons.settings_outlined, color: AppColors.primaryDark, size: 22),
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
  // TABBAR MELINTANG DENGAN 2 MENU:
  // 1. "🚨 Info Bencana" (Default Aktif)
  // 2. "📖 Buku Saku"
  // ==========================================
  Widget _buildStickyTabBar() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderLight),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          // Menu 1: "🚨 Info Bencana"
          Expanded(
            child: GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _selectedTabIndex = 0);
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: _selectedTabIndex == 0 ? AppColors.primaryDark : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Center(
                  child: Text(
                    '🚨 Info Bencana',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: _selectedTabIndex == 0 ? Colors.white : AppColors.textSlate,
                    ),
                  ),
                ),
              ),
            ),
          ),

          // Menu 2: "📖 Buku Saku"
          Expanded(
            child: GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _selectedTabIndex = 1);
                showModalBottomSheet(
                  context: context,
                  shape: const RoundedRectangleBorder(
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(20),
                    ),
                  ),
                  builder: (context) => const BukuSakuSheet(),
                );
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: _selectedTabIndex == 1 ? AppColors.primaryDark : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Center(
                  child: Text(
                    '📖 Buku Saku',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: _selectedTabIndex == 1 ? Colors.white : AppColors.textSlate,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // ISI TAB 1: INFO BENCANA (State Dinamis)
  // Responsif 2 Kondisi: Kondisi Aman vs Kondisi Darurat
  // ==========================================
  Widget _buildInfoBencanaBody() {
    if (_isLoadingAlerts) {
      return const Center(child: CircularProgressIndicator());
    }
    return _buildActualAlertBody();
  }

  /// Isi tab Info Bencana: peringatan aktif + riwayat 30 hari dari server.
  Widget _buildActualAlertBody() {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildCurrentAlertSection(),
          const SizedBox(height: 14),
          _buildHistorySectionHeader(),
          if (_showHistory) _buildHistoryList(),
          // Tombol simulasi hanya ada pada build demo pameran.
          if (widget.showDemoControls) ...[
            const SizedBox(height: 20),
            Tooltip(
              message: 'Tampilkan mode darurat untuk demonstrasi (data contoh)',
              child: OutlinedButton.icon(
                onPressed: _toggleEmergencyMode,
                icon: const Icon(
                  Icons.warning_amber_rounded,
                  size: 18,
                  color: Color(0xFFDC2626),
                ),
                label: Text(
                  'Simulasikan Peringatan Darurat',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFFDC2626),
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  side: const BorderSide(color: Color(0xFFEF4444), width: 1.2),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  backgroundColor: const Color(0xFFFEF2F2),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Bagian atas: peringatan yang masih berlaku.
  ///
  /// Tiga kondisi dibedakan tegas:
  /// 1. Sumber gagal -> "belum dapat diperbarui" (bukan "aman").
  /// 2. Sumber OK, daftar kosong -> "tidak ada peringatan aktif".
  /// 3. Ada peringatan -> kartu peringatan.
  Widget _buildCurrentAlertSection() {
    final feed = _alertFeed;
    if (feed == null || !feed.available) {
      return _buildStatusBox(
        icon: Icons.cloud_off_rounded,
        accent: const Color(0xFFB45309),
        title: 'Status peringatan belum dapat diperbarui',
        message:
            'Server peringatan tidak dapat dihubungi. Ini bukan berarti kondisi aman. '
            'Riwayat yang tersimpan tetap ditampilkan di bawah.',
        action: TextButton.icon(
          onPressed: _loadAlerts,
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: Text(
            'Coba lagi',
            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800),
          ),
        ),
      );
    }

    if (feed.active.isEmpty) {
      return _buildStatusBox(
        icon: Icons.check_circle_rounded,
        accent: const Color(0xFF059669),
        title: 'Tidak ada peringatan aktif yang tercatat',
        message:
            'Sumber peringatan (${_sourceLabel(feed)}) berhasil diperiksa dan tidak '
            'ada peringatan bencana yang berlaku di Kota Padang saat ini.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(
              Icons.warning_amber_rounded,
              color: Color(0xFFDC2626),
              size: 20,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Peringatan Aktif',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  color: AppColors.primaryDarkest,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ...feed.active.map(_buildAlertCard),
      ],
    );
  }

  /// Judul bagian riwayat + jumlah kejadian.
  Widget _buildHistorySectionHeader() {
    final feed = _alertFeed;
    final count = (feed != null && feed.available) ? feed.history.length : 0;
    final label = count > 0
        ? 'Riwayat ${AlertRepository.historyDays} Hari Terakhir ($count)'
        : 'Riwayat ${AlertRepository.historyDays} Hari Terakhir';

    return Row(
      children: [
        const Icon(Icons.history_rounded, color: AppColors.primary, size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: AppColors.primaryDarkest,
            ),
          ),
        ),
        IconButton(
          onPressed: () => setState(() => _showHistory = !_showHistory),
          icon: Icon(
            _showHistory ? Icons.expand_less_rounded : Icons.expand_more_rounded,
            color: AppColors.primary,
          ),
          tooltip: _showHistory ? 'Sembunyikan riwayat' : 'Tampilkan riwayat',
        ),
      ],
    );
  }

  /// Daftar riwayat. Kosong dibedakan dari gagal dimuat.
  Widget _buildHistoryList() {
    final feed = _alertFeed;
    if (feed == null || !feed.available) {
      return Text(
        'Riwayat tidak dapat dimuat.',
        style: GoogleFonts.plusJakartaSans(
          fontSize: 12.5,
          color: AppColors.textSlate,
        ),
      );
    }
    if (feed.history.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.borderLight),
        ),
        child: Text(
          'Belum ada kejadian yang tercatat dalam '
          '${AlertRepository.historyDays} hari terakhir.',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 12.5,
            color: AppColors.textSlate,
            height: 1.4,
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: feed.history.map(_buildHistoryTile).toList(),
    );
  }

  /// Nama sumber yang benar-benar dipakai server, ditampilkan apa adanya.
  String _sourceLabel(AlertFeed feed) {
    final names = feed.history
        .map((item) => item.sourceName)
        .whereType<String>()
        .where((name) => name.isNotEmpty)
        .toSet();
    return names.isEmpty ? 'sumber resmi' : names.join(', ');
  }

  /// Kartu satu peringatan aktif. Waktu kejadian dan sumber ditulis eksplisit
  /// agar tidak dibaca sebagai "bencana sedang berlangsung".
  Widget _buildAlertCard(AlertItem item) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFEF4444), width: 1.6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            item.title,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: const Color(0xFF7F1D1D),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            [
              item.affectedArea,
              if (item.magnitudeLabel.isNotEmpty) item.magnitudeLabel,
              if (item.sourceName != null) item.sourceName!,
            ].join(' • '),
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11.5,
              color: const Color(0xFF991B1B),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Kejadian: ${_formatWaktu(item.publishedAt)}',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppColors.textSlate,
            ),
          ),
        ],
      ),
    );
  }

  /// Satu baris riwayat: judul, waktu, wilayah, magnitudo.
  Widget _buildHistoryTile(AlertItem item) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            item.title,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: AppColors.primaryDarkest,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            [
              _formatWaktu(item.publishedAt),
              item.affectedArea,
              if (item.magnitudeLabel.isNotEmpty) item.magnitudeLabel,
            ].join(' • '),
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11,
              color: AppColors.textSlate,
            ),
          ),
        ],
      ),
    );
  }

  /// Kotak status generik: kondisi terpantau / gagal memuat.
  Widget _buildStatusBox({
    required IconData icon,
    required Color accent,
    required String title,
    required String message,
    Widget? action,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.35), width: 1.4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: accent, size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    color: AppColors.primaryDarkest,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            message,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12.5,
              color: AppColors.textSlate,
              height: 1.45,
            ),
          ),
          if (action != null) ...[
            const SizedBox(height: 4),
            Align(alignment: Alignment.centerLeft, child: action),
          ],
        ],
      ),
    );
  }

  /// Format waktu lokal singkat, mis. "04 Des 2026 08:32 WIB".
  String _formatWaktu(DateTime? waktu) {
    if (waktu == null) return 'waktu tidak tersedia';
    final local = waktu.toLocal();
    const bulan = [
      'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
      'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
    ];
    final jam = local.hour.toString().padLeft(2, '0');
    final menit = local.minute.toString().padLeft(2, '0');
    return '${local.day.toString().padLeft(2, '0')} ${bulan[local.month - 1]} '
        '${local.year} $jam:$menit WIB';
  }

  // ISI TAB 2: BUKU SAKU (Offline Guide)
  // 4 Panduan Edukasi Sederhana:
  // - Item 1: 🫨 Panduan Saat Gempa
  // - Item 2: 🌊 Panduan Evakuasi Tsunami
  // - Item 3: 🌧️ Saat Terjadi Banjir
  // - Item 4: 🎒 Checklist Tas Siaga
  // ==========================================
  Widget _buildBukuSakuBody() {
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
      children: [
        // Subtitle Buku Saku
        Padding(
          padding: const EdgeInsets.only(bottom: 12, left: 4),
          child: Text(
            'Panduan Siaga Darurat (Bisa Dibaca Offline)',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textSlate,
            ),
          ),
        ),

        // Item 1: 🫨 Panduan Saat Gempa
        _buildBukuSakuItem(
          emoji: '🫨',
          title: 'Panduan Saat Gempa',
          subtitle: 'Drop, Cover, Hold On & Lindungi Kepala',
          onTap: () => _showGuideDetail(
            title: 'Panduan Saat Gempa',
            emoji: '🫨',
            points: [
              '1. Berlutut, Lindungi Kepala, dan Berlindung di bawah meja kokoh (Drop, Cover, Hold On).',
              '2. Jauhi jendela kaca, cermin, dan benda gantung yang rawan roboh.',
              '3. Jika berada di luar ruangan, jauhi tiang listrik, baliho, dan lereng perbukitan.',
              '4. Setelah guncangan mereda, periksa bahaya kebakaran dan segera keluar menuju tanah lapang.',
            ],
          ),
        ),

        const SizedBox(height: 12),

        // Item 2: 🌊 Panduan Evakuasi Tsunami
        _buildBukuSakuItem(
          emoji: '🌊',
          title: 'Panduan Evakuasi Tsunami',
          subtitle: 'Aturan 20-20-20 & Menuju Zona Hijau >15 mdpl',
          onTap: () => _showGuideDetail(
            title: 'Panduan Evakuasi Tsunami',
            emoji: '🌊',
            points: [
              '1. Kenali Rumus 20-20-20: Jika gempa terasa 20 detik, Anda punya 20 menit untuk lari ke elevasi 20 meter.',
              '2. Jika air laut surut tiba-tiba atau tercium bau garam pekat, segera lari tanpa menunggu peringatan sirine.',
              '3. Jangan gunakan mobil atau motor karena memicu kemacetan total; berjalan kaki atau berlari jauh lebih efektif.',
              '4. Manfaatkan Tempat Evakuasi Sementara (TES) bertingkat kokoh jika tidak sempat mencapai perbukitan.',
            ],
          ),
        ),

        const SizedBox(height: 12),

        // Item 3: 🌧️ Saat Terjadi Banjir
        _buildBukuSakuItem(
          emoji: '🌧️',
          title: 'Saat Terjadi Banjir',
          subtitle: 'Matikan Sekring Listrik & Waspadai Arus Deras',
          onTap: () => _showGuideDetail(
            title: 'Saat Terjadi Banjir',
            emoji: '🌧️',
            points: [
              '1. Segera matikan sekring utama listrik dan putuskan regulator tabung gas.',
              '2. Amankan surat berharga (ijazah, sertifikat, KK) ke dalam kantong plastik kedap air.',
              '3. Hindari berjalan atau menyeberangi arus banjir melebihi batas lutut karena rentan terseret.',
              '4. Waspadai hewan berbisa (ular/kalajengking) yang ikut terbawa genangan banjir.',
            ],
          ),
        ),

        const SizedBox(height: 12),

        // Item 4: 🎒 Checklist Tas Siaga
        _buildBukuSakuItem(
          emoji: '🎒',
          title: 'Checklist Tas Siaga',
          subtitle: 'Perlengkapan 72 Jam Bertahan Hidup Mandiri',
          onTap: () => _showGuideDetail(
            title: 'Checklist Tas Siaga',
            emoji: '🎒',
            points: [
              '1. Air minum botol (min. 3 liter per anggota keluarga) & biskuit/makanan kaleng siap santap.',
              '2. Kotak P3K, obat rutin pribadi, plester luka, dan antiseptik.',
              '3. Senter LED baterai cadangan, peluit darurat frekuensi tinggi, dan korek api kedap air.',
              '4. Powerbank baterai penuh, fotokopi KTP/KK, uang tunai secukupnya, dan baju ganti hangat.',
            ],
          ),
        ),

        const SizedBox(height: 24),
      ],
    );
  }

  Widget _buildBukuSakuItem({
    required String emoji,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Container(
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
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                // Ikon Besar di Kiri
                Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    color: AppColors.mintAccent.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Center(
                    child: Text(
                      emoji,
                      style: const TextStyle(fontSize: 26),
                    ),
                  ),
                ),
                const SizedBox(width: 14),

                // Judul Teks Tebal di Tengah & Sub-teks
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primaryDarkest,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5,
                          color: AppColors.textSlate,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),

                // Ikon Panah di Kanan
                const Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.textSlate,
                  size: 24,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showGuideDetail({
    required String title,
    required String emoji,
    required List<String> points,
  }) {
    HapticFeedback.lightImpact();
    showSigapModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 20,
          bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
        ),
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(emoji, style: const TextStyle(fontSize: 28)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      title,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: AppColors.primaryDarkest,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Tutup panduan',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              ...points.map(
                (p) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.check_circle_outline_rounded, size: 16, color: AppColors.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          p,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13,
                            color: AppColors.primaryDarkest,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryDark,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  child: Text(
                    'SAYA MENGERTI',
                    style: GoogleFonts.plusJakartaSans(
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ==========================================
  // ATURAN GLOBAL: FIXED BOTTOM NAVIGATION BAR
  // 4 Menu: 1. Beranda, 2. Peringatan (Aktif), 3. Peta Siaga, 4. Keluarga
  // ==========================================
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
            icon: Icon(Icons.warning_rounded),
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

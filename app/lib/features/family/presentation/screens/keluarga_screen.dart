import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:sigap/core/navigation/sigap_transitions.dart';
import 'package:sigap/core/theme/app_colors.dart';
import 'package:sigap/features/alerts/presentation/screens/peringatan_screen.dart';
import 'package:sigap/features/dashboard/presentation/screens/home_screen.dart';
import 'package:sigap/features/map/presentation/screens/peta_screen.dart';
import 'package:sigap/features/family/data/family_repository.dart';
import 'package:sigap/features/family/presentation/widgets/family_invite_panel.dart';
import 'package:sigap/features/profile/presentation/screens/profile_screen.dart';
import 'package:sigap/features/settings/presentation/screens/pengaturan_screen.dart';

/// Screen Komponen Tab Keempat: "KeluargaScreen"
///
/// Halaman ini dirancang untuk komunikasi cepat saat jaringan sibuk
/// dan pengguna sedang panik:
/// - Header (Profil & Pengaturan) dan Bottom Navigation Bar FIXED/STICKY.
/// - Tab "Keluarga" di menu bawah berada dalam state Aktif (Hijau Tua).
/// - 1. Bar "Status Saya" — nilai dan waktu berasal dari server, bukan klaim UI.
/// - 2. Panel Keluarga berbasis ID SIGAP (data server) di widget terpisah.
/// - 3. Aksi darurat hanya dibagikan ke grup tujuan; tidak ada panggilan ke
///      BPBD/SAR/112 dan tidak ada klaim bahwa pesan sudah dibaca.
class KeluargaScreen extends StatefulWidget {
  final VoidCallback? onNavigateToDashboard;
  final VoidCallback? onNavigateToAlerts;
  final VoidCallback? onNavigateToMap;
  final Function(int)? onTabSelected;
  final bool embedded;
  final FamilyRepository? repository;

  const KeluargaScreen({
    super.key,
    this.onNavigateToDashboard,
    this.onNavigateToAlerts,
    this.onNavigateToMap,
    this.onTabSelected,
    this.embedded = false,
    this.repository,
  });

  @override
  State<KeluargaScreen> createState() => _KeluargaScreenState();
}

class _KeluargaScreenState extends State<KeluargaScreen> {
  final int _activeBottomNavIndex = 3; // 3: Keluarga (Aktif)

  late final FamilyRepository _repo;

  /// Status terakhir yang **dikonfirmasi server**, atau ``null`` bila belum ada.
  FamilyStatusAck? _myStatus;
  String? _myStatusError;
  bool _sendingStatus = false;

  /// Grup tujuan status. Wajib terlihat sebelum pengguna menekan kirim.
  String? _statusGroupId;
  String _statusGroupName = '';

  String titikKumpul = "Belum diatur";

  @override
  void initState() {
    super.initState();
    _repo = widget.repository ?? FamilyRepository.instance;
    _loadStatus();
  }

  /// Membaca grup tujuan + status sendiri dari server.
  Future<void> _loadStatus() async {
    try {
      final groups = await _repo.myGroups();
      if (!mounted) return;
      if (groups.isEmpty) {
        setState(() {
          _myStatus = null;
          _statusGroupId = null;
          _statusGroupName = '';
          _myStatusError = null;
        });
        return;
      }
      final group = groups.firstWhere(
        (g) => g.id == _statusGroupId,
        orElse: () => groups.first,
      );
      final ack = await _repo.myStatus(group.id);
      if (!mounted) return;
      setState(() {
        _statusGroupId = group.id;
        _statusGroupName = group.name;
        _myStatus = ack;
        _myStatusError = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(
        () => _myStatusError = e.statusCode == 401
            ? 'Sesi berakhir. Silakan masuk kembali.'
            : e.firstErrorMessage,
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _myStatusError = 'Status keluarga gagal dimuat.');
    }
  }


  @override
  void dispose() {
    super.dispose();
  }

  // ==========================================
  // LOGIKA NAVIGASI BOTTOM BAR
  // ==========================================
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
    } else if (index == 1) {
      if (widget.onNavigateToAlerts != null) {
        widget.onNavigateToAlerts!();
      } else {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (context) => const PeringatanScreen()),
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
    }
  }
  // ==========================================
  // 1. MODAL UBAH STATUS SAYA (server-backed)
  // ==========================================
  String _statusLabel(String status) {
    switch (status) {
      case 'safe':
        return 'AMAN';
      case 'need_help':
        return 'BUTUH BANTUAN';
      default:
        return status;
    }
  }

  /// Kirim status ke grup tujuan. Sukses hanya diumumkan **setelah** server
  /// mengonfirmasi; kegagalan tampil sebagai "Belum terkonfirmasi".
  Future<void> _submitStatus(String status) async {
    final groupId = _statusGroupId;
    if (groupId == null) {
      _snack('Belum ada grup tujuan. Buat atau gabung grup keluarga dulu.');
      return;
    }
    if (_sendingStatus) return;
    setState(() => _sendingStatus = true);
    try {
      final ack = await _repo.shareStatus(groupId: groupId, status: status);
      if (!mounted) return;
      setState(() {
        _myStatus = ack;
        _myStatusError = null;
      });
      _snack(
        'Status ${_statusLabel(ack.status)} tersimpan untuk grup '
        '$_statusGroupName. Tidak ada panggilan ke petugas.',
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _myStatus = null;
        _myStatusError = e.statusCode == 401
            ? 'Sesi berakhir. Silakan masuk kembali.'
            : 'Belum terkonfirmasi: ${e.firstErrorMessage}';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _myStatus = null;
        _myStatusError =
            'Belum terkonfirmasi. Periksa koneksi lalu muat ulang.';
      });
    } finally {
      if (mounted) setState(() => _sendingStatus = false);
    }
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(message),
        ),
      );
  }

  void _showChangeStatusModal() {
    HapticFeedback.mediumImpact();
    if (_statusGroupId == null) {
      _snack('Buat atau gabung grup keluarga dulu agar status bisa dibagikan.');
      return;
    }
    showSigapModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.85,
          ),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 5,
                    decoration: BoxDecoration(
                      color: AppColors.borderLight,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Perbarui Status Anda',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primaryDarkest,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Dibagikan ke grup: $_statusGroupName',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              color: AppColors.textSlate,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.close_rounded,
                        color: AppColors.textSlate,
                      ),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 12),


                // Batasan keselamatan terlihat SEBELUM klik, bukan tooltip.
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFB45309)),
                  ),
                  child: Text(
                    'Status ini hanya dikirim ke grup keluarga di atas. Tidak '
                    'ada panggilan ke BPBD, SAR, atau 112, dan tidak ada bukti '
                    'pesan sudah dibaca. Untuk darurat, hubungi layanan resmi.',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11.5,
                      color: const Color(0xFF7C2D12),
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                _buildStatusOption(
                  title: 'SAYA AMAN',
                  subtitle: 'Kondisi baik, berada di lokasi yang aman.',
                  isSelected: _myStatus?.status == 'safe',
                  selectedBorderColor: const Color(0xFF10B981),
                  selectedBgColor: const Color(0xFFECFDF5),
                  onTap: () => _submitStatus('safe'),
                ),
                const SizedBox(height: 10),
                _buildStatusOption(
                  title: 'BUTUH BANTUAN',
                  subtitle: 'Terjebak, terluka, atau perlu pertolongan segera.',
                  isSelected: _myStatus?.status == 'need_help',
                  selectedBorderColor: const Color(0xFFEF4444),
                  selectedBgColor: const Color(0xFFFEF2F2),
                  onTap: () => _submitStatus('need_help'),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Tutup'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildStatusOption({
    required String title,
    required String subtitle,
    required bool isSelected,
    required Color selectedBorderColor,
    required Color selectedBgColor,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: isSelected ? selectedBgColor : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSelected ? selectedBorderColor : AppColors.borderLight,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13.5,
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
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Icon(
              isSelected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
              color: isSelected ? selectedBorderColor : AppColors.borderLight,
              size: 22,
            ),
          ],
        ),
      ),
    );
  }
  // ==========================================
  // HELPER WARNA & ICON STATUS
  // ==========================================
  // ==========================================
  // MAIN BUILD
  // ==========================================
  @override
  Widget build(BuildContext context) {
    final listContent = Column(
      children: [
        // FIXED HEADER (Profil & Pengaturan)
        if (!widget.embedded) _buildFixedHeader(),

        // 1. BAR "STATUS SAYA" (Di Bagian Paling Atas)
        _buildMyStatusBar(),

        // KONTEN BODY: DAFTAR ANGGOTA KELUARGA (Vertical List)
        Expanded(
          child: RefreshIndicator(
            color: AppColors.primaryDark,
            onRefresh: () async {
              HapticFeedback.lightImpact();
              await Future.delayed(const Duration(milliseconds: 500));
              if (mounted) setState(() {});
            },
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 90),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // CARD TITIK KUMPUL KELUARGA
                  _buildTitikKumpulCard(),
                  const SizedBox(height: 12),

                  // Sub-header ringkas (tanpa angka anggota/baterai karangan)
                  Row(
                    children: [
                      const Icon(
                        Icons.people_alt_rounded,
                        size: 18,
                        color: AppColors.primaryDark,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Keluarga',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primaryDarkest,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // 1b. PANEL KELUARGA BERBASIS ID SIGAP (data server).
                  // Daftar anggota, undangan, dan alias hanya dari server.
                  FamilyInvitePanel(repository: _repo),

                  const SizedBox(height: 18),

                  // Edukasi Singkat Jaringan Darurat
                  _buildOfflineNoticeBanner(),
                ],
              ),
            ),
          ),
        ),
      ],
    );

    if (widget.embedded) {
      return Stack(
        children: [
          listContent,
          Positioned(
            right: 18,
            bottom: 18,
            child: FloatingActionButton.extended(
              heroTag: 'fab_add_family_embedded',
              // Aksi tambah anggota ada di panel ID SIGAP (bukan modal lokal).
              onPressed: _loadStatus,
              backgroundColor: AppColors.primaryDark,
              elevation: 4,
              icon: const Icon(Icons.person_add_rounded, color: Colors.white, size: 20),
              label: Text(
                'Muat ulang status',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      );
    }

    return Scaffold(
      backgroundColor: AppColors.backgroundCream,

      // ATURAN GLOBAL 1: FIXED / STICKY HEADER (Profil & Pengaturan)
      body: SafeArea(
        child: listContent,
      ),

      // 4. TOMBOL TAMBAH KELUARGA (Floating Action Button Melayang di Kanan Bawah)
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'fab_add_family',
        // Muat ulang dari server; undang anggota dilakukan dari panel ID SIGAP.
        onPressed: _loadStatus,
        backgroundColor: AppColors.primaryDark,
        elevation: 4,
        icon: const Icon(Icons.person_add_rounded, color: Colors.white, size: 20),
        label: Text(
          'Muat ulang status',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: Colors.white,
          ),
        ),
      ),

      // ATURAN GLOBAL 2: FIXED / STICKY BOTTOM NAVIGATION BAR (Tab Keluarga Aktif)
      bottomNavigationBar: _buildBottomNavigationBar(),
    );
  }

  // ==========================================
  // ATURAN GLOBAL: FIXED HEADER (Profil & Pengaturan)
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
          // Avatar Profil Pengguna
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
              child: const Icon(
                Icons.family_restroom_rounded,
                color: Colors.white,
                size: 20,
              ),
            ),
          ),
          const SizedBox(width: 12),

          // Judul Header
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Pantauan Keluarga',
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
                      decoration: const BoxDecoration(
                        color: Color(0xFF10B981),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'Jaringan Darurat Padang Siaga',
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

          // Indikator Mode Komunikasi
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.mintAccent,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFB7DAC4), width: 1),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.wifi_tethering_rounded, color: Color(0xFF15803D), size: 14),
                const SizedBox(width: 4),
                Text(
                  'Siaga Jaringan',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF065F46),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(width: 6),

          // Tombol Pengaturan
          IconButton(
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
  // 1. BAR "STATUS SAYA" (Di Bagian Paling Atas)
  // Satu kartu tipis memanjang (compact card)
  // - Teks Kiri: "Status Anda:"
  // - Tengah: Badge hijau "🟢 AMAN (Update 2 mnt lalu)"
  // - Kanan: Tombol kecil (TextButton) "Ubah Status"
  // ==========================================
  Widget _buildMyStatusBar() {
    final status = _myStatus;
    final Color statusColor;
    final String label;
    if (_myStatusError != null) {
      statusColor = const Color(0xFFB45309);
      label = 'Belum terkonfirmasi';
    } else if (status == null) {
      statusColor = AppColors.textSlate;
      label = _statusGroupId == null
          ? 'Belum ada grup'
          : 'Belum memberi kabar';
    } else {
      statusColor = status.status == 'need_help'
          ? const Color(0xFFEF4444)
          : const Color(0xFF10B981);
      final time = status.reportedAt;
      label = time == null
          ? _statusLabel(status.status)
          : '${_statusLabel(status.status)} · '
              '${time.toLocal().toString().substring(0, 16)}';
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: statusColor.withValues(alpha: 0.35),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          // Teks Kiri: "Status Anda:"
          Text(
            'Status Anda:',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: AppColors.primaryDarkest,
            ),
          ),
          const SizedBox(width: 8),

          // Tengah: Badge hijau "🟢 AMAN (Update 2 mnt lalu)"
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                label,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: statusColor,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          const SizedBox(width: 8),

          // Kanan: Tombol kecil (TextButton) "Ubah Status"
          TextButton(
            onPressed: _showChangeStatusModal,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: const Size(50, 28),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              foregroundColor: AppColors.primaryDark,
            ),
            child: Text(
              'Ubah Status',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: AppColors.primaryDark,
                decoration: TextDecoration.underline,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // CARD & MODAL TITIK KUMPUL KELUARGA
  // ==========================================
  Widget _buildTitikKumpulCard() {
    return Card(
      color: AppColors.mintAccent.withValues(alpha: 0.6),
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: AppColors.borderLight.withValues(alpha: 0.8)),
      ),
      child: ListTile(
        leading: const Icon(Icons.location_on, color: Colors.red),
        title: Text(
          'Titik Kumpul Keluarga',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: AppColors.primaryDarkest,
          ),
        ),
        subtitle: Text(
          titikKumpul,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: AppColors.textSlate,
          ),
        ),
        trailing: ElevatedButton(
          onPressed: _showPilihTitikKumpulModal,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primaryDark,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            minimumSize: const Size(60, 32),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: Text(
            'Atur',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }

  void _showPilihTitikKumpulModal() {
    final List<String> daftarLokasi = [
      'Masjid Raya Sumbar',
      'Gedung TES UNP',
      'Kantor BPBD Padang',
    ];

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return Container(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Pilih Titik Kumpul Keluarga',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppColors.primaryDarkest,
                ),
              ),
              const SizedBox(height: 12),
              ...daftarLokasi.map(
                (lokasi) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.location_on, color: Colors.red),
                  title: Text(
                    lokasi,
                    style: GoogleFonts.plusJakartaSans(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onTap: () {
                    setState(() {
                      titikKumpul = lokasi;
                    });
                    Navigator.pop(context);
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ==========================================
  Widget _buildOfflineNoticeBanner() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.mintAccent.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.borderLight.withValues(alpha: 0.7)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline_rounded, color: AppColors.primaryDark, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Saat offline',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primaryDarkest,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Tidak ada SMS otomatis. Muat ulang saat jaringan tersedia untuk memeriksa status.',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11,
                    color: AppColors.textSlate,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // ATURAN GLOBAL: FIXED BOTTOM NAVIGATION BAR
  // 4 Menu: 1. Beranda, 2. Peringatan, 3. Peta Siaga, 4. Keluarga (Aktif)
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
            icon: Icon(Icons.family_restroom_rounded),
            activeIcon: Icon(Icons.family_restroom_rounded),
            label: 'Keluarga',
          ),
        ],
      ),
    );
  }
}

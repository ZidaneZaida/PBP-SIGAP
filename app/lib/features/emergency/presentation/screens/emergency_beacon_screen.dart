/// Layar FE-09: Suar SOS Darurat tanpa sinyal.
///
/// Tiga saluran bantuan yang seluruhnya berjalan di perangkat:
/// 1. Pemancar BLE (`SIGAP-SOS`) agar perangkat sekitar/tim SAR mendeteksi posisi.
/// 2. Sirene akustik berulang agar korban terdengar dari balik reruntuhan.
/// 3. Strobo Morse `... --- ...` untuk panduan visual saat gelap.
///
/// Layar memakai latar gelap pekat untuk menghemat baterai AMOLED pada mode
/// darurat, dan tidak melakukan panggilan jaringan sama sekali.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:sigap/core/theme/app_colors.dart';
import 'package:sigap/features/evacuation/data/evacuation_location_service.dart';

import '../../data/beacon_device.dart';
import '../../domain/beacon_models.dart';
import '../emergency_beacon_controller.dart';
import '../../../../widgets/permission_rationale.dart';

class EmergencyBeaconScreen extends StatefulWidget {
  /// Lokasi terakhir yang tercatat (opsional) untuk ditampilkan ke pengguna.
  final BeaconLastLocation? lastLocation;

  /// Injeksi perangkat untuk pengujian; default memakai plugin native.
  final EmergencyBeaconDevice? device;

  /// Injeksi layanan lokasi untuk pengujian; default memakai GPS perangkat.
  final EvacuationLocationService? locationService;

  /// Pengendali siap pakai (opsional) agar dapat dipakai ulang oleh pemanggil.
  final EmergencyBeaconController? controller;

  const EmergencyBeaconScreen({
    super.key,
    this.lastLocation,
    this.device,
    this.locationService,
    this.controller,
  });

  @override
  State<EmergencyBeaconScreen> createState() => _EmergencyBeaconScreenState();
}

class _EmergencyBeaconScreenState extends State<EmergencyBeaconScreen> {
  static const Color _background = Color(0xFF000000);
  static const Color _surface = Color(0xFF101413);
  static const Color _danger = Color(0xFFEF4444);
  static const Color _ok = Color(0xFF10B981);

  late final EmergencyBeaconController _controller;
  bool _ownsController = false;

  late final EvacuationLocationService _locationService;

  /// Koordinat terakhir yang berhasil dibaca dari GPS (null bila gagal).
  ///
  /// `initialLocation` dari pemanggil dipakai lebih dulu agar koordinat yang
  /// sudah diketahui tidak perlu diambil ulang saat baterai menipis.
  BeaconLastLocation? _lastLocation;

  @override
  void initState() {
    super.initState();
    final injected = widget.controller;
    if (injected != null) {
      _controller = injected;
    } else {
      _controller = EmergencyBeaconController(
        device: widget.device ?? DefaultEmergencyBeaconDevice.instance,
      );
      _ownsController = true;
    }
    _locationService =
        widget.locationService ?? DefaultEvacuationLocationService.instance;
    _lastLocation = widget.lastLocation;
    _controller.addListener(_onStateChanged);
    _controller.initialize();
    if (_lastLocation == null) {
      unawaited(_refreshLocation());
    }
  }

  /// Mengambil koordinat terakhir untuk ditampilkan pada kartu lokasi.
  ///
  /// Gagal membaca GPS bukan kondisi fatal: suar tetap dapat dinyalakan dan
  /// kartu menampilkan status "belum tersedia" secara jujur.
  Future<void> _refreshLocation() async {
    final result = await _locationService.fetchCurrentLocation();
    if (!mounted || result.isFallback) return;
    setState(() {
      _lastLocation = BeaconLastLocation(
        result.position.latitude,
        result.position.longitude,
      );
    });
  }

  @override
  void dispose() {
    _controller.removeListener(_onStateChanged);
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  /// Menjalankan aksi lalu menampilkan hasilnya lewat snackbar gelap.
  Future<void> _run(
    Future<BeaconActionResult> Function() action,
  ) async {
    HapticFeedback.mediumImpact();
    final result = await action();
    if (!mounted) return;
    _showMessage(result.message, isError: !result.ok);
  }

  /// Menyalakan/mematikan Suar BLE.
  ///
  /// Izin Bluetooth dijelaskan lebih dulu, menegaskan bahwa suara SOS bersifat
  /// 100% di perangkat dan tidak mengirim data ke server.
  Future<void> _toggleBleWithRationale() async {
    final state = _controller.state;
    if (!state.bleActive && state.bleCapability != BeaconCapability.unsupported) {
      final allowed = await showPermissionRationale(
        context,
        icon: Icons.bluetooth_rounded,
        title: 'Izin Bluetooth Diperlukan',
        reason: 'Bluetooth dipakai agar perangkat di sekitar dapat menemukan '
            'suar darurat Anda.',
        dataNote: 'Suar SOS sepenuhnya bekerja di perangkat. Tidak ada data '
            'yang dikirim ke server maupun ke pihak ketiga.',
      );
      if (!mounted || !allowed) return;
    }
    await _run(_controller.toggleBle);
  }

  void _showMessage(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isError ? _danger : _surface,
        duration: const Duration(seconds: 4),
        content: Text(
          message,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
      ),
    );
  }

  /// Dialog konfirmasi sebelum mematikan semua saluran suar.
  ///
  /// Karena mematikan suar dapat menghilangkan satu-satunya tanda keberadaan
  /// korban, aksi ini tidak boleh terjadi karena salah tekan.
  Future<void> _confirmStopAll() async {
    HapticFeedback.heavyImpact();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          'Hentikan Semua Suar?',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: Colors.white,
          ),
        ),
        content: Text(
          'Setelah dihentikan, tim SAR dan warga sekitar tidak lagi menerima sinyal keberadaan Anda. Hentikan hanya bila Anda sudah merasa aman atau ingin menghemat baterai.',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13,
            color: const Color(0xFFB9C4C0),
            height: 1.45,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Biarkan Aktif',
              style: GoogleFonts.plusJakartaSans(
                fontWeight: FontWeight.w700,
                color: _ok,
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: _danger,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Text(
              'Ya, Hentikan',
              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    await _controller.stopAll();
    if (!mounted) return;
    _showMessage('Semua saluran suar darurat dihentikan.');
  }

  @override
  Widget build(BuildContext context) {
    final state = _controller.state;

    return Scaffold(
      backgroundColor: _background,
      appBar: AppBar(
        backgroundColor: _background,
        elevation: 0,
        foregroundColor: Colors.white,
        titleSpacing: 0,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: const BoxDecoration(
                color: Color(0x33EF4444),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.sensors_rounded, color: _danger, size: 18),
            ),
            const SizedBox(width: 9),
            Text(
              'Suar SOS Offline',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Buka Pengaturan aplikasi untuk mengatur izin Bluetooth',
            onPressed: _controller.openAppSettings,
            icon: const Icon(Icons.settings_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
          children: [
            _buildStatusBanner(state),
            const SizedBox(height: 14),
            _buildLastLocationCard(),
            const SizedBox(height: 16),
            _beaconTile(
              icon: Icons.bluetooth_searching_rounded,
              title: 'Suar BLE (SIGAP-SOS)',
              subtitle: state.bleActive
                  ? 'Memancarkan sinyal darurat. Perangkat di sekitar dapat mendeteksi Anda.'
                  : 'Pancarkan sinyal Bluetooth agar tim SAR mendeteksi keberadaan Anda.',
              active: state.bleActive,
              enabled: state.bleCapability != BeaconCapability.unsupported,
              onPressed: () => _toggleBleWithRationale(),
              trailingLabel: state.bleActive ? 'MATIKAN' : 'AKTIFKAN',
            ),
            const SizedBox(height: 12),
            _beaconTile(
              icon: Icons.campaign_rounded,
              title: 'Sirene Akustik',
              subtitle: state.sirenActive
                  ? 'Sirene berbunyi berulang. Naikkan volume perangkat untuk jangkauan lebih jauh.'
                  : 'Bunyikan sirene keras berulang agar terdengar dari balik reruntuhan.',
              active: state.sirenActive,
              enabled: true,
              onPressed: () => _run(_controller.toggleSiren),
              trailingLabel: state.sirenActive ? 'MATIKAN' : 'AKTIFKAN',
            ),
            const SizedBox(height: 12),
            _beaconTile(
              icon: Icons.flashlight_on_rounded,
              title: 'Strobo Morse',
              subtitle: state.strobeActive
                  ? 'Berkedip pola ${state.pattern.morseCode} — sandi darurat internasional.'
                  : 'Kedipkan lampu kilat dengan sandi Morse agar posisi Anda terlihat saat gelap.',
              active: state.strobeActive,
              enabled: state.torchCapability != BeaconCapability.noHardware &&
                  state.torchCapability != BeaconCapability.unsupported,
              onPressed: () => _run(_controller.toggleStrobe),
              trailingLabel: state.strobeActive ? 'MATIKAN' : 'AKTIFKAN',
            ),
            const SizedBox(height: 14),
            if (state.strobeActive || state.torchCapability == BeaconCapability.supported)
              _buildPatternSelector(state),
            const SizedBox(height: 18),
            _buildStopAllButton(state),
            const SizedBox(height: 18),
            _buildSafetyNotes(),
          ],
        ),
      ),
    );
  }

  /// Banner ringkasan: berapa saluran aktif dan peringatan baterai.
  Widget _buildStatusBanner(BeaconScreenState state) {
    final active = state.anyActive;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: active ? const Color(0x1FEF4444) : _surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: active ? _danger : const Color(0xFF2A3230),
          width: 1.2,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            active ? Icons.warning_amber_rounded : Icons.info_outline_rounded,
            color: active ? _danger : const Color(0xFF9CB8AD),
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  active
                      ? '${state.activeChannelCount} saluran suar aktif'
                      : 'Suar belum aktif',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: active ? const Color(0xFFFCA5A5) : Colors.white,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  active
                      ? 'Tetap di tempat aman. Suar bekerja tanpa internet; baterai akan lebih cepat terkuras.'
                      : 'Aktifkan minimal satu saluran bila Anda terjebak dan tidak dapat menghubungi bantuan.',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    color: const Color(0xFFB9C4C0),
                    height: 1.4,
                  ),
                ),
                if (state.errorMessage != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    state.errorMessage!,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFFFCA5A5),
                      height: 1.4,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Kartu lokasi terakhir yang tercatat.
  ///
  /// Bila lokasi belum tersedia, ditampilkan apa adanya — aplikasi tidak pernah
  /// menampilkan koordinat perkiraan seolah-olah posisi nyata korban.
  Widget _buildLastLocationCard() {
    final location = _lastLocation;
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF2A3230)),
      ),
      child: Row(
        children: [
          const Icon(Icons.my_location_rounded, color: _ok, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Koordinat terakhir tercatat',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF9CB8AD),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  location?.label ?? 'Belum tersedia — aktifkan GPS perangkat',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Satu kartu saluran suar dengan tombol aktif/mati.
  Widget _beaconTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool active,
    required bool enabled,
    required VoidCallback onPressed,
    required String trailingLabel,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: active ? _ok : const Color(0xFF2A3230),
          width: active ? 1.4 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: active ? const Color(0x1F10B981) : const Color(0xFF1B211F),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  icon,
                  color: active ? _ok : const Color(0xFF9CB8AD),
                  size: 20,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  title,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
              if (active)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0x3310B981),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    'AKTIF',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w900,
                      color: _ok,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 9),
          Text(
            subtitle,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              color: const Color(0xFFB9C4C0),
              height: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: ElevatedButton.icon(
              onPressed: enabled ? onPressed : null,
              icon: Icon(
                active ? Icons.stop_circle_outlined : Icons.play_circle_outline,
                size: 19,
              ),
              label: Text(
                enabled ? trailingLabel : 'TIDAK DIDUKUNG PERANGKAT',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.3,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: active ? const Color(0xFF1F2937) : _danger,
                foregroundColor: Colors.white,
                disabledBackgroundColor: const Color(0xFF1B211F),
                disabledForegroundColor: const Color(0xFF6B7A74),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Pemilih pola kedip strobo.
  Widget _buildPatternSelector(BeaconScreenState state) {
    return Row(
      children: [
        Text(
          'Pola kedip:',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF9CB8AD),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: MorsePattern.values.map((pattern) {
              final selected = state.pattern == pattern;
              return Tooltip(
                message: 'Kode Morse ${pattern.morseCode}',
                child: ChoiceChip(
                  label: Text(
                    pattern.label,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: selected ? Colors.black : const Color(0xFFB9C4C0),
                    ),
                  ),
                  selected: selected,
                  onSelected: (_) => _controller.setPattern(pattern),
                  backgroundColor: _surface,
                  selectedColor: _ok,
                  side: const BorderSide(color: Color(0xFF2A3230)),
                  showCheckmark: false,
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  /// Tombol besar untuk menghentikan semua saluran sekaligus.
  Widget _buildStopAllButton(BeaconScreenState state) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: OutlinedButton.icon(
        onPressed: state.anyActive ? _confirmStopAll : null,
        icon: const Icon(Icons.power_settings_new_rounded),
        label: Text(
          'HENTIKAN SEMUA SUAR',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13,
            fontWeight: FontWeight.w900,
            letterSpacing: 0.4,
          ),
        ),
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          disabledForegroundColor: const Color(0xFF6B7A74),
          side: BorderSide(
            color: state.anyActive ? _danger : const Color(0xFF2A3230),
            width: 1.4,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
    );
  }

  /// Catatan keselamatan & batasan mode darurat.
  Widget _buildSafetyNotes() {
    const notes = [
      'Suar ini bekerja tanpa internet dan tanpa server SIGAP.',
      'Jangkauan BLE terbatas 30–70 meter; dekatkan ponsel ke jalur akses tim SAR.',
      'Hemat baterai: matikan saluran yang tidak diperlukan setelah bantuan tiba.',
      'Tetap di tempat aman dan ketuk benda keras berirama sebagai tanda tambahan.',
    ];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF0B0F0E),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF1F2624)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Panduan Singkat',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 8),
          ...notes.map(
            (note) => Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 5, right: 7),
                    child: Icon(Icons.circle, size: 5, color: Color(0xFF9CB8AD)),
                  ),
                  Expanded(
                    child: Text(
                      note,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        color: const Color(0xFFB9C4C0),
                        height: 1.45,
                      ),
                    ),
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

/// Warna aksen modul suar, diekspor untuk pemakaian di layar lain.
const Color emergencyBeaconAccent = AppColors.alertAwas;

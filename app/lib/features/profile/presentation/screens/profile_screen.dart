import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sigap/core/network/api_client.dart';
import 'package:sigap/core/network/api_config.dart';
import 'package:sigap/core/network/token_manager.dart';
import 'package:sigap/core/theme/app_colors.dart';
import 'package:sigap/core/widgets/sigap_logo.dart';
import 'package:sigap/features/alerts/presentation/screens/alerts_screen.dart';
import 'package:sigap/features/auth/data/auth_service.dart';
import 'package:sigap/features/family/presentation/screens/family_assistance_screen.dart';
import 'package:sigap/features/map/presentation/screens/risk_map_screen.dart';
import 'package:sigap/features/settings/presentation/screens/settings_screen.dart';

/// Screen Profil SIGAP Kota Padang.
class ProfileScreen extends StatefulWidget {
  final VoidCallback? onNavigateToDashboard;
  final VoidCallback? onNavigateToAlerts;
  final VoidCallback? onNavigateToMap;
  final VoidCallback? onNavigateToFamily;
  final VoidCallback? onNavigateToSettings;
  final AuthService? authService;
  final ImagePicker? imagePicker;

  const ProfileScreen({
    super.key,
    this.onNavigateToDashboard,
    this.onNavigateToAlerts,
    this.onNavigateToMap,
    this.onNavigateToFamily,
    this.onNavigateToSettings,
    this.authService,
    this.imagePicker,
  });

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  // Form Controllers sesuai Mockup
  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;
  late final TextEditingController _emailController;
  late final TextEditingController _addressController;

  String _sigapId = '';
  String _photoUrl = '';
  String? _error;
  bool _busy = true;
  bool _uploadingPhoto = false;
  late final AuthService _authService = widget.authService ?? AuthService();
  late final ImagePicker _picker = widget.imagePicker ?? ImagePicker();

  @override
  void initState() {
    super.initState();
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        systemNavigationBarColor: AppColors.backgroundCream,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
    );

    _nameController = TextEditingController();
    _phoneController = TextEditingController();
    _emailController = TextEditingController();
    _addressController = TextEditingController();
    _load();
  }

  /// Menyinkronkan perubahan nama/foto profil ke cache lokal agar Beranda ikut terbarui.
  Future<void> _syncCachedProfile({String? fullName, String? photoUrl}) async {
    final existing = await TokenManager.getUserData() ?? <String, dynamic>{};
    var changed = false;
    if (fullName != null &&
        fullName.isNotEmpty &&
        existing['full_name'] != fullName) {
      existing['full_name'] = fullName;
      changed = true;
    }
    if (photoUrl != null && existing['photo_url'] != photoUrl) {
      existing['photo_url'] = photoUrl;
      changed = true;
    }
    if (!changed) return;
    await TokenManager.saveUserData(existing);
    AuthService.profileVersion.value++;
  }

  Future<void> _load() async {
    try {
      final d = await ApiClient().get(ApiConfig.me);
      if (!mounted) return;
      _sigapId = d['id'] as String;
      _nameController.text = d['full_name'] as String;
      _emailController.text = d['email'] as String;
      _phoneController.text = d['profile']?['phone'] ?? '';
      _addressController.text = d['profile']?['address_note'] ?? '';
      _photoUrl = d['profile']?['photo_url']?.toString() ?? '';
      await _syncCachedProfile(
        fullName: _nameController.text,
        photoUrl: _photoUrl,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = null;
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'Profil gagal dimuat');
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _addressController.dispose();
    super.dispose();
  }

  // Hitung inisial nama
  String get _initials {
    final words = _nameController.text.trim().split(' ');
    if (words.isEmpty || words.first.isEmpty) return '—';
    if (words.length == 1) return words.first.substring(0, 1).toUpperCase();
    return (words[0][0] + words[1][0]).toUpperCase();
  }

  /// Menentukan tipe MIME gambar yang diizinkan server dari nama berkas atau magic bytes.
  String? _resolveImageMime(String filename, List<int> bytes) {
    final lower = filename.toLowerCase();
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) {
      return 'image/jpeg';
    }
    if (lower.endsWith('.png')) {
      return 'image/png';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'image/jpeg';
    }
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A) {
      return 'image/png';
    }
    return null;
  }

  /// Memastikan ekstensi nama berkas selaras dengan [mimeType] untuk upload multipart.
  String _ensureImageFilename(String rawName, String mimeType) {
    final trimmed = rawName.trim();
    final lower = trimmed.toLowerCase();
    if (mimeType == 'image/png') {
      if (lower.endsWith('.png')) return trimmed;
      return trimmed.isEmpty ? 'avatar.png' : '$trimmed.png';
    }
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return trimmed;
    return trimmed.isEmpty ? 'avatar.jpg' : '$trimmed.jpg';
  }

  /// Memilih foto dari [source], memvalidasi format/ukuran, lalu mengunggahnya ke backend.
  Future<void> _pickAndUploadPhoto(ImageSource source) async {
    if (_uploadingPhoto) return;
    const maxBytes = 5 * 1024 * 1024;
    try {
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 85,
      );
      if (picked == null || !mounted) return;

      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      if (bytes.length > maxBytes) {
        _showSnack('Ukuran foto melebihi batas 5 MB.', isError: true);
        return;
      }

      final mimeType = _resolveImageMime(picked.name, bytes);
      if (mimeType == null) {
        _showSnack('Format foto harus JPEG atau PNG.', isError: true);
        return;
      }
      final filename = _ensureImageFilename(picked.name, mimeType);

      setState(() => _uploadingPhoto = true);
      final uploadedUrl = await _authService.uploadProfilePhoto(
        bytes: bytes,
        filename: filename,
        mimeType: mimeType,
      );
      if (!mounted) return;
      setState(() => _photoUrl = uploadedUrl);
      _showSnack('Foto profil berhasil diperbarui.');
    } on ApiException catch (e) {
      if (mounted) {
        _showSnack(e.firstErrorMessage, isError: true);
      }
    } catch (_) {
      if (mounted) {
        _showSnack('Gagal mengunggah foto profil. Coba lagi.', isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _uploadingPhoto = false);
      }
    }
  }

  /// Menampilkan pesan status singkat di bagian bawah layar.
  void _showSnack(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor:
              isError ? Colors.red.shade700 : AppColors.primaryDark,
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  void _showPhotoOptionsModal() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Ganti Foto Profil',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppColors.primaryDark,
              ),
            ),
            const SizedBox(height: 16),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(
                Icons.camera_alt_outlined,
                color: AppColors.primaryDark,
              ),
              title: Text(
                'Ambil Foto Kamera',
                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                'Gunakan kamera ponsel untuk swafoto profil (maks. 5 MB)',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  color: AppColors.textSlate,
                ),
              ),
              onTap: () {
                Navigator.pop(ctx);
                _pickAndUploadPhoto(ImageSource.camera);
              },
            ),
            const Divider(color: AppColors.borderLight),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(
                Icons.photo_library_outlined,
                color: AppColors.primaryDark,
              ),
              title: Text(
                'Pilih dari Galeri',
                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                'Pilih foto JPEG/PNG dari penyimpanan perangkat',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  color: AppColors.textSlate,
                ),
              ),
              onTap: () {
                Navigator.pop(ctx);
                _pickAndUploadPhoto(ImageSource.gallery);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _saveProfile() async {
    setState(() => _busy = true);
    try {
      await ApiClient().patch(
        ApiConfig.me,
        body: {
          'full_name': _nameController.text.trim(),
          'profile': {
            'phone': _phoneController.text.trim(),
            'address_note': _addressController.text.trim(),
          },
        },
      );
      await _syncCachedProfile(
        fullName: _nameController.text.trim(),
        photoUrl: _photoUrl,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Profil berhasil disimpan.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Perubahan belum terkonfirmasi.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
  // ==========================================
  // BUILD METHOD
  // ==========================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundCream,
      body: _error != null
          ? Center(
              child: TextButton(
                onPressed: _load,
                child: Text('$_error · Coba lagi'),
              ),
            )
          : _busy
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 1. Header (SIGAP Brand + PDG Time + Settings Gear + Active Profile Icon)
                    _buildHeader(),
                    const SizedBox(height: 24),

                    // 2. Title & Subtitle
                    Text(
                      'Profil',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 27,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primaryDark,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Kelola data pribadi dan preferensi kesiapsiagaan Anda.',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w400,
                        color: const Color(0xFF5C6B61),
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 20),

                    // 3. Card 1: Avatar & Basic Identity
                    _buildIdentityCard(),
                    const SizedBox(height: 16),

                    // 4. Card 2: Form Data Pribadi
                    _buildPersonalDataCard(),
                    const SizedBox(height: 24),

                    // 5. Tombol Utama: SIMPAN PERUBAHAN
                    _buildSaveButton(),
                    const SizedBox(height: 30),
                  ],
                ),
              ),
            ),
      bottomNavigationBar: _buildBottomNavigationBar(),
    );
  }

  // ==========================================
  // COMPONENT BUILDERS
  // ==========================================

  Widget _buildHeader() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        const Flexible(
          child: SigapLogo(
            size: 26,
            showText: true,
            textColor: AppColors.primaryDark,
          ),
        ),
        const SizedBox(width: 8),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Profil akun',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.primaryDark,
              ),
            ),
            const SizedBox(width: 14),
            IconButton(
              tooltip: 'Pengaturan',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              onPressed: () {
                if (widget.onNavigateToSettings != null) {
                  widget.onNavigateToSettings!();
                } else {
                  Navigator.of(context).push(
                    PageRouteBuilder(
                      pageBuilder: (context, a1, a2) => SettingsScreen(
                        onNavigateToDashboard: () =>
                            Navigator.of(context).pop(),
                        onNavigateToAlerts: () => Navigator.of(context).pop(),
                        onNavigateToMap: () => Navigator.of(context).pop(),
                        onNavigateToFamily: () => Navigator.of(context).pop(),
                      ),
                      transitionsBuilder: (context, a1, a2, child) =>
                          FadeTransition(opacity: a1, child: child),
                    ),
                  );
                }
              },
              icon: const Icon(
                Icons.settings_outlined,
                size: 20,
                color: AppColors.primaryDark,
              ),
            ),
            const SizedBox(width: 10),
            // Profile Icon with Active Mint Container
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: AppColors.mintAccent,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.person_outline_rounded,
                size: 20,
                color: AppColors.primaryDark,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildIdentityCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderLight.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Avatar Foto atau Inisial
              Stack(
                children: [
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.mintAccent,
                      border: Border.all(
                        color: AppColors.primaryDark,
                        width: 1.2,
                      ),
                    ),
                    child: ClipOval(
                      child: _photoUrl.isNotEmpty
                          ? Image.network(
                              _photoUrl,
                              width: 60,
                              height: 60,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => Center(
                                child: Text(
                                  _initials,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.primaryDark,
                                  ),
                                ),
                              ),
                            )
                          : Center(
                              child: Text(
                                _initials,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.primaryDark,
                                ),
                              ),
                            ),
                    ),
                  ),
                  if (_uploadingPhoto)
                    Positioned.fill(
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.45),
                          shape: BoxShape.circle,
                        ),
                        child: const Center(
                          child: SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _nameController.text,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textDark,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'ID SIGAP $_sigapId',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12.5,
                        color: AppColors.textSlate,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // GANTI FOTO Button
          SizedBox(
            width: double.infinity,
            height: 42,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                side: const BorderSide(
                  color: AppColors.borderLight,
                  width: 1.2,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onPressed: _uploadingPhoto ? null : _showPhotoOptionsModal,
              child: Text(
                _uploadingPhoto ? 'MENGUNGGAH...' : 'GANTI FOTO',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textDark,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPersonalDataCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderLight.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Nama lengkap
          _buildFormField(
            label: 'Nama lengkap',
            controller: _nameController,
            onChanged: (val) => setState(() {}),
          ),
          const SizedBox(height: 16),

          // 2. Nomor telepon
          _buildFormField(
            label: 'Nomor telepon',
            controller: _phoneController,
            keyboardType: TextInputType.phone,
          ),
          const SizedBox(height: 16),

          // 3. Email
          _buildFormField(
            label: 'Email',
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
          ),
          const SizedBox(height: 16),

          // 4. Alamat
          _buildFormField(
            label: 'Alamat',
            controller: _addressController,
            maxLines: 2,
          ),
        ],
      ),
    );
  }

  Widget _buildFormField({
    required String label,
    required TextEditingController controller,
    TextInputType? keyboardType,
    int maxLines = 1,
    ValueChanged<String>? onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: AppColors.textDark,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppColors.borderLight),
          ),
          child: TextField(
            controller: controller,
            readOnly: controller == _emailController,
            maxLines: maxLines,
            keyboardType: keyboardType,
            onChanged: onChanged,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: AppColors.textDark,
            ),
            decoration: const InputDecoration(
              contentPadding: EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 12,
              ),
              border: InputBorder.none,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSaveButton() {
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primaryDark,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          elevation: 0,
        ),
        onPressed: _saveProfile,
        child: Text(
          'SIMPAN PERUBAHAN',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
            color: Colors.white,
            letterSpacing: 0.5,
          ),
        ),
      ),
    );
  }

  // ==========================================
  // BOTTOM NAVIGATION BAR (Navigasi ke 4 Tab Utama)
  // ==========================================

  Widget _buildBottomNavigationBar() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(
          top: BorderSide(
            color: AppColors.borderLight.withValues(alpha: 0.7),
            width: 1.0,
          ),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            _buildNavPill(
              index: 0,
              icon: Icons.dashboard_rounded,
              label: 'Dashboard',
              onTap: () {
                if (widget.onNavigateToDashboard != null) {
                  widget.onNavigateToDashboard!();
                } else {
                  Navigator.of(context).pop();
                }
              },
            ),
            _buildNavPill(
              index: 1,
              icon: Icons.notifications_none_rounded,
              label: 'Peringatan',
              onTap: () {
                if (widget.onNavigateToAlerts != null) {
                  widget.onNavigateToAlerts!();
                } else {
                  Navigator.of(context).pushReplacement(
                    PageRouteBuilder(
                      pageBuilder: (context, a1, a2) => AlertsScreen(
                        onNavigateToDashboard: () {
                          Navigator.of(context).pop();
                        },
                      ),
                      transitionsBuilder: (context, a1, a2, child) =>
                          FadeTransition(opacity: a1, child: child),
                    ),
                  );
                }
              },
            ),
            _buildNavPill(
              index: 2,
              icon: Icons.map_rounded,
              label: 'Peta risiko',
              onTap: () {
                if (widget.onNavigateToMap != null) {
                  widget.onNavigateToMap!();
                } else {
                  Navigator.of(context).pushReplacement(
                    PageRouteBuilder(
                      pageBuilder: (context, a1, a2) => RiskMapScreen(
                        onNavigateToDashboard: () {
                          Navigator.of(context).pop();
                        },
                      ),
                      transitionsBuilder: (context, a1, a2, child) =>
                          FadeTransition(opacity: a1, child: child),
                    ),
                  );
                }
              },
            ),
            _buildNavPill(
              index: 3,
              icon: Icons.group_rounded,
              label: 'Keluarga & Bantuan',
              onTap: () {
                if (widget.onNavigateToFamily != null) {
                  widget.onNavigateToFamily!();
                } else {
                  Navigator.of(context).pushReplacement(
                    PageRouteBuilder(
                      pageBuilder: (context, a1, a2) => FamilyAssistanceScreen(
                        onNavigateToDashboard: () {
                          Navigator.of(context).pop();
                        },
                      ),
                      transitionsBuilder: (context, a1, a2, child) =>
                          FadeTransition(opacity: a1, child: child),
                    ),
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNavPill({
    required int index,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 56,
          margin: const EdgeInsets.symmetric(horizontal: 2),
          decoration: BoxDecoration(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 20, color: AppColors.textSlate),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textSlate,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

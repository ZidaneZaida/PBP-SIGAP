import 'package:flutter/material.dart';
import 'package:sigap/core/network/api_client.dart';
import 'package:sigap/core/theme/app_colors.dart';
import 'package:sigap/core/validation/validators.dart';
import 'package:sigap/features/auth/data/auth_service.dart';
import 'package:sigap/features/auth/presentation/screens/login_screen.dart';

/// Menampilkan modal bottom sheet untuk mengubah kata sandi akun aktif.
///
/// Memvalidasi kata sandi saat ini, kata sandi baru minimal 8 karakter,
/// konfirmasi kecocokan, serta memperbarui token sesi setelah berhasil.
Future<void> showChangePasswordSheet(
  BuildContext context, {
  AuthService? authService,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) =>
        _ChangePasswordSheet(authService: authService ?? AuthService()),
  );
}

/// Menampilkan modal bottom sheet konfirmasi hapus akun permanen dengan
/// re-autentikasi kata sandi.
Future<void> showDeleteAccountSheet(
  BuildContext context, {
  AuthService? authService,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) =>
        _DeleteAccountSheet(authService: authService ?? AuthService()),
  );
}

class _ChangePasswordSheet extends StatefulWidget {
  final AuthService authService;

  const _ChangePasswordSheet({required this.authService});

  @override
  State<_ChangePasswordSheet> createState() => _ChangePasswordSheetState();
}

class _ChangePasswordSheetState extends State<_ChangePasswordSheet> {
  final _formKey = GlobalKey<FormState>();
  final _oldController = TextEditingController();
  final _newController = TextEditingController();
  final _confirmController = TextEditingController();

  bool _showOld = false;
  bool _showNew = false;
  bool _showConfirm = false;
  bool _submitting = false;
  String? _oldServerError;
  String? _newServerError;
  String? _generalError;

  @override
  void dispose() {
    _oldController.dispose();
    _newController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  /// Mengirim permintaan perubahan kata sandi ke backend dan memetakan galat.
  Future<void> _submit() async {
    setState(() {
      _oldServerError = null;
      _newServerError = null;
      _generalError = null;
    });
    if (!_formKey.currentState!.validate() || _submitting) {
      return;
    }

    setState(() => _submitting = true);
    try {
      await widget.authService.changePassword(
        oldPassword: _oldController.text,
        newPassword: _newController.text,
      );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger
        ..clearSnackBars()
        ..showSnackBar(
          const SnackBar(
            content: Text('Kata sandi berhasil diperbarui.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
    } on ApiException catch (e) {
      if (!mounted) return;
      final errors = e.errors ?? const <String, dynamic>{};
      String? extractField(String key) {
        final val = errors[key];
        if (val is List && val.isNotEmpty) return val.first.toString();
        if (val != null) return val.toString();
        return null;
      }

      setState(() {
        _submitting = false;
        _oldServerError = extractField('old_password');
        _newServerError = extractField('new_password');
        if (_oldServerError == null && _newServerError == null) {
          _generalError = e.statusCode == 429
              ? 'Terlalu banyak percobaan. Silakan coba lagi nanti.'
              : e.firstErrorMessage;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _generalError = 'Gagal memperbarui kata sandi. Coba lagi.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 20,
          bottom: MediaQuery.of(context).viewInsets.bottom + 20,
        ),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Ubah kata sandi',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Tutup',
                      icon: const Icon(Icons.close_rounded),
                      onPressed:
                          _submitting ? null : () => Navigator.pop(context),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                const Text(
                  'Perangkat lain yang masih masuk akan otomatis dikeluarkan setelah kata sandi diubah.',
                  style: TextStyle(fontSize: 13, color: AppColors.textSlate),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _oldController,
                  obscureText: !_showOld,
                  enabled: !_submitting,
                  decoration: InputDecoration(
                    labelText: 'Kata sandi saat ini',
                    errorText: _oldServerError,
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      tooltip: _showOld
                          ? 'Sembunyikan kata sandi'
                          : 'Tampilkan kata sandi',
                      icon: Icon(
                        _showOld
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                      onPressed: () => setState(() => _showOld = !_showOld),
                    ),
                  ),
                  validator: (val) => Validators.requiredField(
                    val,
                    fieldName: 'Kata sandi saat ini',
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _newController,
                  obscureText: !_showNew,
                  enabled: !_submitting,
                  decoration: InputDecoration(
                    labelText: 'Kata sandi baru',
                    errorText: _newServerError,
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      tooltip: _showNew
                          ? 'Sembunyikan kata sandi'
                          : 'Tampilkan kata sandi',
                      icon: Icon(
                        _showNew
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                      onPressed: () => setState(() => _showNew = !_showNew),
                    ),
                  ),
                  validator: (val) {
                    final base = Validators.passwordMin8(val);
                    if (base != null) return base;
                    if (val == _oldController.text) {
                      return 'Kata sandi baru harus berbeda dari kata sandi saat ini';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _confirmController,
                  obscureText: !_showConfirm,
                  enabled: !_submitting,
                  decoration: InputDecoration(
                    labelText: 'Konfirmasi kata sandi baru',
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      tooltip: _showConfirm
                          ? 'Sembunyikan kata sandi'
                          : 'Tampilkan kata sandi',
                      icon: Icon(
                        _showConfirm
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                      onPressed: () =>
                          setState(() => _showConfirm = !_showConfirm),
                    ),
                  ),
                  validator: (val) {
                    if (val == null || val.isEmpty) {
                      return 'Konfirmasi kata sandi tidak boleh kosong';
                    }
                    if (val != _newController.text) {
                      return 'Konfirmasi kata sandi tidak sama';
                    }
                    return null;
                  },
                ),
                if (_generalError != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _generalError!,
                    style: TextStyle(
                      color: Colors.red.shade700,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  height: 48,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primaryDark,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _submitting ? null : _submit,
                    child: _submitting
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                Colors.white,
                              ),
                            ),
                          )
                        : const Text('SIMPAN KATA SANDI'),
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

class _DeleteAccountSheet extends StatefulWidget {
  final AuthService authService;

  const _DeleteAccountSheet({required this.authService});

  @override
  State<_DeleteAccountSheet> createState() => _DeleteAccountSheetState();
}

class _DeleteAccountSheetState extends State<_DeleteAccountSheet> {
  final _passwordController = TextEditingController();
  bool _showPassword = false;
  bool _submitting = false;
  String? _errorMessage;

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  /// Menjalankan penghapusan akun permanen setelah verifikasi kata sandi.
  Future<void> _submit() async {
    final password = _passwordController.text;
    if (password.isEmpty || _submitting) return;

    setState(() {
      _submitting = true;
      _errorMessage = null;
    });

    try {
      await widget.authService.deleteAccount(password: password);
      if (!mounted) return;
      final navigator = Navigator.of(context);
      final messenger = ScaffoldMessenger.of(context);
      navigator.pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (_) => false,
      );
      messenger
        ..clearSnackBars()
        ..showSnackBar(
          const SnackBar(
            content: Text('Akun Anda telah dihapus.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorMessage = e.statusCode == 429
            ? 'Terlalu banyak percobaan. Silakan coba lagi nanti.'
            : e.firstErrorMessage;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorMessage = 'Gagal menghapus akun. Silakan coba lagi.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final canSubmit = !_submitting && _passwordController.text.isNotEmpty;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 20,
          bottom: MediaQuery.of(context).viewInsets.bottom + 20,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Hapus akun permanen',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: Colors.red.shade800,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Tutup',
                    icon: const Icon(Icons.close_rounded),
                    onPressed:
                        _submitting ? null : () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'Tindakan ini tidak dapat dibatalkan. Profil Anda akan dihapus, Anda dikeluarkan dari grup keluarga, dan seluruh sesi aktif dibatalkan.',
                style: TextStyle(
                  fontSize: 13,
                  color: AppColors.textSlate,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _passwordController,
                obscureText: !_showPassword,
                enabled: !_submitting,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'Masukkan kata sandi Anda',
                  errorText: _errorMessage,
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    tooltip: _showPassword
                        ? 'Sembunyikan kata sandi'
                        : 'Tampilkan kata sandi',
                    icon: Icon(
                      _showPassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                    onPressed: () =>
                        setState(() => _showPassword = !_showPassword),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 48,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red.shade700,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: Colors.red.shade200,
                    disabledForegroundColor: Colors.white,
                  ),
                  onPressed: canSubmit ? _submit : null,
                  child: _submitting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Colors.white,
                            ),
                          ),
                        )
                      : const Text('Hapus Akun Permanen'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


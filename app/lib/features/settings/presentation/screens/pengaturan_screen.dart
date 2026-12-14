import 'package:sigap/widgets/location_picker.dart';
import 'package:flutter/material.dart';
import 'package:sigap/core/network/api_client.dart';
import 'package:sigap/core/network/api_config.dart';
import 'package:sigap/features/auth/data/auth_service.dart';
import 'package:sigap/features/auth/presentation/screens/login_screen.dart';
import 'package:sigap/features/profile/presentation/screens/profile_screen.dart';
import 'package:sigap/features/settings/presentation/widgets/account_security_sheets.dart';
import 'package:sigap/widgets/checklist_tas_siaga.dart';
import 'package:sigap/widgets/legal_links.dart';

class PengaturanScreen extends StatefulWidget {
  final VoidCallback? onNavigateToDashboard;
  final VoidCallback? onNavigateToAlerts;
  final VoidCallback? onNavigateToMap;
  final VoidCallback? onNavigateToFamily;
  final AuthService? authService;

  const PengaturanScreen({
    super.key,
    this.onNavigateToDashboard,
    this.onNavigateToAlerts,
    this.onNavigateToMap,
    this.onNavigateToFamily,
    this.authService,
  });

  @override
  State<PengaturanScreen> createState() => _PengaturanScreenState();
}

class _PengaturanScreenState extends State<PengaturanScreen> {
  static const labels = {
    'alert_enabled': 'Peringatan',
    'news_enabled': 'Berita',
    'family_enabled': 'Keluarga',
  };
  late Future<Map<String, dynamic>> prefs = load();
  bool saving = false;
  Map<String, dynamic> parse(dynamic data) => {
    for (final key in labels.keys) key: data[key] as bool,
    'location_method':data['location_method'] as String,
  };
  Future<Map<String, dynamic>> load() async =>
      parse(await ApiClient().get(ApiConfig.preferences));
  Future<void> save(String key, Object value) async {
    setState(() => saving = true);
    try {
      final data = parse(
        await ApiClient().patch(ApiConfig.preferences, body: {key: value}),
      );
      if (mounted) setState(() => prefs = Future.value(data));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Perubahan belum terkonfirmasi.')),
        );
        setState(() => prefs = load());
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Pengaturan')),
    body: ListView(
      children: [
        ListTile(
          title: const Text('Profil akun'),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const ProfileScreen()),
          ),
        ),
        FutureBuilder<Map<String, dynamic>>(
          future: prefs,
          builder: (context, s) {
            if (s.connectionState != ConnectionState.done) {
              return const LinearProgressIndicator();
            }
            if (!s.hasData) {
              return TextButton(
                onPressed: () => setState(() => prefs = load()),
                child: const Text('Preferensi gagal dimuat · Coba lagi'),
              );
            }
            return Column(
              children: [
                DropdownButtonFormField<String>(decoration:const InputDecoration(labelText:'Metode lokasi pilihan'),initialValue:s.requireData['location_method'],items:[for(final e in locationMethods.entries) DropdownMenuItem(value:e.key,child:Text(e.value))],onChanged:saving?null:(v){if(v!=null)save('location_method',v);}),
                const Text('Metode pilihan tidak memberi izin GPS atau membagikan lokasi.'),
                for (final e in labels.entries)
                  SwitchListTile(
                    title: Text(e.value),
                    value: s.requireData[e.key]!,
                    onChanged: saving ? null : (v) => save(e.key, v),
                  ),
              ],
            );
          },
        ),
        ListTile(
          title: const Text('Checklist Tas Siaga'),
          onTap: () => showModalBottomSheet(
            context: context,
            isScrollControlled: true,
            builder: (_) => const ChecklistTasSiagaSheet(),
          ),
        ),
        ListTile(
          title: const Text('Ubah kata sandi'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => showChangePasswordSheet(
            context,
            authService: widget.authService,
          ),
        ),
        ListTile(
          title: const Text('Keluar akun'),
          onTap: () async {
            final yes = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Keluar akun?'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Batal'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Keluar'),
                  ),
                ],
              ),
            );
            if (yes != true) return;
            await (widget.authService ?? AuthService()).logout();
            if (!context.mounted) return;
            Navigator.pushAndRemoveUntil(
              context,
              MaterialPageRoute(builder: (_) => const LoginScreen()),
              (_) => false,
            );
          },
        ),
        const Divider(height: 24),
        ListTile(
          leading: Icon(Icons.delete_forever_outlined, color: Colors.red.shade700),
          title: Text(
            'Hapus akun',
            style: TextStyle(
              color: Colors.red.shade700,
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: const Text('Menghapus akun permanen dan mencabut semua sesi'),
          onTap: () => showDeleteAccountSheet(
            context,
            authService: widget.authService,
          ),
        ),
        const Divider(height: 24),
        ListTile(
          title: const Text('Kebijakan Privasi & Syarat Ketentuan'),
          trailing: const Icon(Icons.open_in_new_rounded),
          onTap: () => openLegalPage(context, ApiConfig.privacyUrl),
        ),
        // ponytail: versi ditulis manual; pakai package_info_plus bila rilis rutin.
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 24),
          child: Text(
            'SIGAP 1.0.0 · Data gempa: BMKG (data.bmkg.go.id). '
            'Bukan sistem peringatan dini resmi; ikuti arahan BMKG dan BPBD.',
          ),
        ),
      ],
    ),
  );
}

typedef SettingsScreen = PengaturanScreen;

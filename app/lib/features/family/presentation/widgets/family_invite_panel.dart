import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:sigap/core/network/token_manager.dart';
import 'package:sigap/core/theme/app_colors.dart';
import 'package:sigap/features/family/data/family_repository.dart';

/// Panel keluarga berbasis ID SIGAP.
///
/// 1. **ID SIGAP Saya** — dibagikan ke anggota keluarga (bukan email/nomor HP).
/// 2. **Undang dengan ID** — hanya admin grup; penerima tetap harus menerima.
/// 3. **Undangan masuk** — penerima memilih Terima atau Tolak.
///
/// Alias ("panggilan") bersifat pribadi: tiap anggota menamai anggota lain
/// menurut hubungannya sendiri, dan hanya dirinya yang melihat alias itu.
class FamilyInvitePanel extends StatefulWidget {
  final FamilyRepository? repository;
  final String? groupId;

  const FamilyInvitePanel({super.key, this.repository, this.groupId});

  @override
  State<FamilyInvitePanel> createState() => _FamilyInvitePanelState();
}

class _FamilyInvitePanelState extends State<FamilyInvitePanel> {
  late final FamilyRepository _repo;
  final _idController = TextEditingController();

  String? _myId;
  String? _groupId;
  List<FamilyGroupDto> _groups = const [];
  List<FamilyInvitationDto> _incoming = const [];
  List<FamilyInvitationDto> _sent = const [];
  List<FamilyMemberDto> _members = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repo = widget.repository ?? FamilyRepository.instance;
    _groupId = widget.groupId;
    _load();
  }

  @override
  void dispose() {
    _idController.dispose();
    super.dispose();
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// Memuat ID akun, grup, undangan, dan anggota.
  ///
  /// Inbox undangan dimuat **independen** dari daftar grup: penerima yang belum
  /// punya grup tetap harus melihat undangan masuk. Kegagalan apa pun
  /// ditampilkan sebagai box peringatan dan **tidak** diubah menjadi daftar
  /// kosong, agar "belum ada" tidak tertukar dengan "gagal memuat".
  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    final errors = <String>[];
    var incoming = <FamilyInvitationDto>[];
    var sent = <FamilyInvitationDto>[];
    var members = <FamilyMemberDto>[];
    var groups = <FamilyGroupDto>[];
    var groupId = _groupId;

    String describe(Object e) {
      if (e is ApiException) {
        return e.statusCode == 401
            ? 'Sesi berakhir. Silakan masuk kembali.'
            : e.firstErrorMessage;
      }
      return 'Tidak dapat menghubungi server keluarga.';
    }

    try {
      _myId = (await TokenManager.getUserData())?['id']?.toString();
    } catch (_) {
      errors.add('ID SIGAP tidak dapat dibaca dari sesi.');
    }

    try {
      groups = await _repo.myGroups();
    } catch (e) {
      errors.add('Daftar grup gagal dimuat: ${describe(e)}');
    }

    // Pilihan grup harus tetap terlihat: pakai grup yang diminta, atau grup
    // pertama yang adminnya sendiri, atau grup pertama.
    if (groups.isNotEmpty &&
        !groups.any((g) => g.id == groupId)) {
      groupId = (groups.firstWhere(
        (g) => g.isGroupAdmin,
        orElse: () => groups.first,
      ))
          .id;
    }

    try {
      final inbox = await _repo.invitations();
      incoming = inbox.incoming;
      sent = inbox.sent;
    } catch (e) {
      errors.add('Undangan gagal dimuat: ${describe(e)}');
    }

    if (groupId != null) {
      try {
        members = await _repo.members(groupId);
      } catch (e) {
        errors.add('Anggota gagal dimuat: ${describe(e)}');
      }
    }

    if (!mounted) return;
    setState(() {
      _groups = groups;
      _groupId = groupId;
      _incoming = incoming;
      _sent = sent;
      _members = members;
      _error = errors.isEmpty ? null : errors.join('\n');
      _loading = false;
    });
  }

  /// Mengundang akun berdasarkan ID. Pesan mengikuti respons server, bukan
  /// asumsi bahwa undangan langsung menjadi keanggotaan.
  Future<void> _invite() async {
    final groupId = _groupId;
    if (groupId == null) return;
    final id = _idController.text.trim();
    if (id.isEmpty) {
      _snack('Masukkan ID SIGAP anggota yang ingin diundang.');
      return;
    }
    try {
      final invitation = await _repo.invite(groupId: groupId, userId: id);
      _idController.clear();
      _snack(
        'Undangan tersimpan untuk ${invitation.invitedUserName}. '
        'Menunggu jawaban dari akun tersebut.',
      );
      await _load();
    } on ApiException catch (e) {
      _snack(e.firstErrorMessage);
    } catch (_) {
      _snack('Undangan belum terkirim. Periksa koneksi lalu coba lagi.');
    }
  }

  /// Membuat grup baru; pembuat menjadi admin dan langsung dipilih.
  Future<void> _createGroup() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Buat grup keluarga'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 100,
          decoration: const InputDecoration(
            labelText: 'Nama grup',
            hintText: 'Contoh: Keluarga Rani',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('Buat'),
          ),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    try {
      final group = await _repo.createGroup(name);
      _groupId = group.id;
      _snack('Grup "${group.name}" dibuat. Anda admin grup ini.');
      await _load();
    } on ApiException catch (e) {
      _snack(e.firstErrorMessage);
    } catch (_) {
      _snack('Grup belum dibuat. Periksa koneksi lalu coba lagi.');
    }
  }

  Future<void> _cancelInvitation(FamilyInvitationDto invitation) async {
    final groupId = invitation.groupId;
    try {
      await _repo.cancelInvitation(groupId, invitation.id);
      _snack('Undangan ke ${invitation.invitedUserName} dibatalkan.');
      await _load();
    } on ApiException catch (e) {
      _snack(e.firstErrorMessage);
    } catch (_) {
      _snack('Undangan belum dibatalkan. Coba lagi.');
    }
  }

  /// Grup yang sedang dipilih, bila ada.
  FamilyGroupDto? get _selectedGroup {
    for (final group in _groups) {
      if (group.id == _groupId) return group;
    }
    return null;
  }

  /// Aksi undang/batalkan hanya untuk admin; backend tetap memeriksa hak akses.
  bool get _canInvite => _selectedGroup?.isGroupAdmin ?? false;

  Future<void> _respond(
    FamilyInvitationDto invitation, {
    required bool accept,
  }) async {
    try {
      await _repo.respond(invitation.id, accept: accept);
      _snack(
        accept
            ? 'Anda bergabung dengan ${invitation.groupName}.'
            : 'Undangan dari ${invitation.groupName} ditolak.',
      );
      await _load();
    } on ApiException catch (e) {
      _snack(e.firstErrorMessage);
    } catch (_) {
      _snack('Jawaban belum terkirim. Coba lagi.');
    }
  }

  /// Dialog panggilan. Hanya mengubah tampilan milik pemanggil.
  Future<void> _editAlias(FamilyMemberDto member) async {
    final controller = TextEditingController(text: member.alias);
    final alias = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Atur panggilan'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Contoh: "Adik", "Kakak", atau "Ibu". Hanya Anda yang melihat '
              'panggilan ini — anggota lain tetap melihat nama akun.',
              style: GoogleFonts.plusJakartaSans(fontSize: 12.5),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              maxLength: 50,
              decoration: const InputDecoration(
                labelText: 'Panggilan',
                hintText: 'Kosongkan untuk memakai nama akun',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    if (alias == null || !mounted || _groupId == null) return;
    try {
      await _repo.setAlias(
        groupId: _groupId!,
        userId: member.userId,
        alias: alias,
      );
      _snack('Panggilan tersimpan di akun Anda.');
      await _load();
    } on ApiException catch (e) {
      _snack(e.firstErrorMessage);
    } catch (_) {
      _snack('Panggilan belum tersimpan. Coba lagi.');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error != null) _errorBox(_error!),
        _sectionTitle('ID SIGAP Saya'),
        _myIdCard(),
        const SizedBox(height: 16),
        _sectionTitle('Grup keluarga'),
        _groupCard(),
        if (_canInvite) ...[
          const SizedBox(height: 16),
          _sectionTitle('Undang dengan ID'),
          _inviteCard(),
        ],
        if (_incoming.isNotEmpty) ...[
          const SizedBox(height: 16),
          _sectionTitle('Undangan masuk'),
          ..._incoming.map(_incomingTile),
        ],
        if (_sent.isNotEmpty) ...[
          const SizedBox(height: 16),
          _sectionTitle('Menunggu jawaban'),
          ..._sent.map(_sentTile),
        ],
        if (_members.isNotEmpty) ...[
          const SizedBox(height: 16),
          _sectionTitle('Anggota grup'),
          ..._members.map(_memberTile),
        ],
      ],
    );
  }

  Widget _sectionTitle(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          text,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 14,
            fontWeight: FontWeight.w900,
            color: AppColors.primaryDarkest,
          ),
        ),
      );

  Widget _card({required Widget child}) => Container(
        padding: const EdgeInsets.all(12),
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.borderLight),
        ),
        child: child,
      );

  Widget _errorBox(String message) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFFEF3C7),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFB45309)),
        ),
        child: Row(
          children: [
            const Icon(Icons.cloud_off_rounded, color: Color(0xFFB45309)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12.5,
                  color: const Color(0xFF7C2D12),
                ),
              ),
            ),
            TextButton(onPressed: _load, child: const Text('Coba lagi')),
          ],
        ),
      );

  /// Pemilih grup bernama (bukan `groups.first` diam-diam) + aksi buat grup.
  Widget _groupCard() {
    final selected = _selectedGroup;
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_groups.isEmpty)
            Text(
              'Anda belum memiliki grup keluarga.',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                color: AppColors.textSlate,
              ),
            )
          else ...[
            DropdownButton<String>(
              isExpanded: true,
              value: _groupId,
              items: [
                for (final group in _groups)
                  DropdownMenuItem(
                    value: group.id,
                    child: Text(
                      group.isGroupAdmin
                          ? '${group.name} (Anda admin)'
                          : group.name,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (value) {
                if (value == null || value == _groupId) return;
                setState(() => _groupId = value);
                _load();
              },
            ),
            if (selected != null && !selected.isGroupAdmin)
              Text(
                'Hanya admin grup yang dapat mengundang anggota.',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11.5,
                  color: AppColors.textSlate,
                ),
              ),
          ],
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _createGroup,
            icon: const Icon(Icons.group_add_rounded, size: 18),
            label: const Text('Buat grup baru'),
          ),
        ],
      ),
    );
  }

  Widget _myIdCard() {
    final id = _myId;
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Bagikan ID ini kepada anggota keluarga. Jangan bagikan email '
            'atau kata sandi.',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              color: AppColors.textSlate,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: SelectableText(
                  id ?? 'Belum tersedia — masuk kembali untuk memuat ID.',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (id != null)
                IconButton(
                  tooltip: 'Salin ID SIGAP',
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: id));
                    _snack('ID SIGAP disalin.');
                  },
                  icon: const Icon(Icons.copy_rounded, size: 20),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _inviteCard() => _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Hanya admin grup yang dapat mengundang. Anggota baru bergabung '
              'setelah menerima undangan dari akunnya sendiri.',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                color: AppColors.textSlate,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _idController,
              decoration: const InputDecoration(
                labelText: 'ID SIGAP anggota',
                hintText: 'Tempel ID (UUID) di sini',
              ),
            ),
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: _groupId == null ? null : _invite,
              icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
              label: const Text('Kirim undangan'),
            ),
            if (_groupId == null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Anda belum memiliki grup keluarga. Buat grup terlebih dahulu.',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    color: AppColors.textSlate,
                  ),
                ),
              ),
          ],
        ),
      );

  Widget _incomingTile(FamilyInvitationDto invitation) => _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${invitation.invitedByName} mengundang Anda ke '
              '${invitation.groupName}',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                FilledButton(
                  onPressed: () => _respond(invitation, accept: true),
                  child: const Text('Terima'),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: () => _respond(invitation, accept: false),
                  child: const Text('Tolak'),
                ),
              ],
            ),
          ],
        ),
      );

  Widget _sentTile(FamilyInvitationDto invitation) => _card(
        child: Row(
          children: [
            Expanded(
              child: Text(
                '${invitation.invitedUserName} · ${invitation.groupName}',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(
              'Menunggu jawaban',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11,
                color: AppColors.textSlate,
              ),
            ),
            if (_canInvite)
              IconButton(
                tooltip: 'Batalkan undangan',
                onPressed: () => _cancelInvitation(invitation),
                icon: const Icon(Icons.cancel_outlined, size: 20),
              ),
          ],
        ),
      );

  Widget _memberTile(FamilyMemberDto member) => _card(
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    member.userId == _myId
                        ? '${member.displayName} (Anda)'
                        : member.displayName,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (member.isGroupAdmin)
                    Text(
                      'Admin grup',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        color: AppColors.textSlate,
                      ),
                    ),
                  if (member.alias.isNotEmpty)
                    Text(
                      'Nama akun: ${member.fullName}',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        color: AppColors.textSlate,
                      ),
                    ),
                  Text(
                    member.latestStatus == null
                        ? 'Belum memberi kabar'
                        : 'Status terakhir: ${member.latestStatus}',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11,
                      color: AppColors.textSlate,
                    ),
                  ),
                ],
              ),
            ),
            // Panggilan hanya untuk anggota lain; menamai diri sendiri tidak
            // mengubah apa pun.
            if (member.userId != _myId)
              IconButton(
                tooltip: 'Atur panggilan',
                onPressed: () => _editAlias(member),
                icon: const Icon(Icons.edit_note_rounded, size: 20),
              ),
          ],
        ),
      );

  // Penutup kelas state.
}

import '../../../core/network/api_client.dart';
import '../../../core/network/api_config.dart';

/// Import ulang agar `ApiException` dapat dipakai di `catch` pada layar.
export '../../../core/network/api_client.dart' show ApiException;
/// Satu anggota grup seperti yang dilihat **pemanggil**.
///
/// [displayName] sudah memperhitungkan alias pribadi: bila pemanggil menamai
/// anggota ini "Adik", itulah yang tampil — bukan nama akun.
class FamilyMemberDto {
  final String userId;
  final String fullName;
  final String alias;
  final String displayName;
  final bool isGroupAdmin;
  final String? latestStatus;
  final DateTime? reportedAt;

  const FamilyMemberDto({
    required this.userId,
    required this.fullName,
    required this.displayName,
    this.alias = '',
    this.isGroupAdmin = false,
    this.latestStatus,
    this.reportedAt,
  });

  static FamilyMemberDto? fromJson(Map<String, dynamic> json) {
    final userId = json['user_id']?.toString() ?? '';
    final fullName = json['full_name']?.toString() ?? '';
    if (userId.isEmpty || fullName.isEmpty) return null;
    final latest = json['latest_status'];
    return FamilyMemberDto(
      userId: userId,
      fullName: fullName,
      alias: json['alias']?.toString() ?? '',
      displayName: json['display_name']?.toString() ?? fullName,
      isGroupAdmin: json['is_group_admin'] == true,
      latestStatus:
          latest is Map<String, dynamic> ? latest['status']?.toString() : null,
      reportedAt: latest is Map<String, dynamic>
          ? DateTime.tryParse(latest['reported_at']?.toString() ?? '')
          : null,
    );
  }
}

/// Bukti status yang dikonfirmasi server (bukan klaim klien).
class FamilyStatusAck {
  final String status;
  final String message;
  final bool locationShared;
  final DateTime? reportedAt;

  const FamilyStatusAck({
    required this.status,
    this.message = '',
    this.locationShared = false,
    this.reportedAt,
  });

  /// Membaca payload status. ``null`` hanya bila objeknya kosong sama sekali.
  static FamilyStatusAck? fromJson(Map<String, dynamic> json) {
    final status = json['status']?.toString() ?? '';
    if (status.isEmpty) {
      // Respons GET tanpa laporan: `{"status": null}` berarti belum ada kabar.
      return null;
    }
    return FamilyStatusAck(
      status: status,
      message: json['message']?.toString() ?? '',
      locationShared: json['location_shared'] == true,
      reportedAt: DateTime.tryParse(
        (json['reported_at'] ?? json['created_at'])?.toString() ?? '',
      ),
    );
  }
}

/// Satu grup tempat pemanggil menjadi anggota.
class FamilyGroupDto {
  final String id;
  final String name;
  final bool isGroupAdmin;

  const FamilyGroupDto({
    required this.id,
    required this.name,
    this.isGroupAdmin = false,
  });

  static FamilyGroupDto? fromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString() ?? '';
    if (id.isEmpty) return null;
    final name = json['name']?.toString() ?? '';
    return FamilyGroupDto(
      id: id,
      name: name.isEmpty ? 'Grup tanpa nama' : name,
      isGroupAdmin: json['is_group_admin'] == true,
    );
  }
}

/// Undangan anggota berbasis ID SIGAP.
class FamilyInvitationDto {
  final String id;
  final String groupId;
  final String groupName;
  final String invitedByName;
  final String invitedUserName;
  final String status;

  const FamilyInvitationDto({
    required this.id,
    required this.groupId,
    required this.groupName,
    required this.invitedByName,
    required this.invitedUserName,
    required this.status,
  });

  static FamilyInvitationDto? fromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString() ?? '';
    if (id.isEmpty) return null;
    return FamilyInvitationDto(
      id: id,
      groupId: json['group_id']?.toString() ?? '',
      groupName: json['group_name']?.toString() ?? '',
      invitedByName: json['invited_by_name']?.toString() ?? '',
      invitedUserName: json['invited_user_name']?.toString() ?? '',
      status: json['status']?.toString() ?? 'pending',
    );
  }
}


/// Repository keluarga: undangan berbasis ID dan alias pribadi.
///
/// Kegagalan jaringan **dilempar** sebagai [ApiException], bukan diubah menjadi
/// daftar kosong — agar UI dapat membedakan "belum ada" dari "gagal memuat".
class FamilyRepository {
  static final FamilyRepository instance = FamilyRepository();

  final ApiClient? client;

  FamilyRepository({this.client});

  ApiClient get _api => client ?? ApiClient();

  /// Daftar grup tempat pemanggil menjadi anggota.
  ///
  /// Memakai `GET /api/family/my-groups/` — **bukan** `GET /api/family/groups/`,
  /// yang di backend hanya menerima POST untuk membuat grup (405 bila dibaca).
  ///
  /// Respons kosong menghasilkan daftar kosong (pengguna belum punya grup),
  /// sedangkan respons dengan format tak dikenal **dilempar** sebagai
  /// [ApiException] agar UI tidak menyamakan "gagal" dengan "belum ada".
  Future<List<FamilyGroupDto>> myGroups() async {
    final response = await _api.get(
      ApiConfig.familyMyGroups,
      requiresAuth: true,
    );
    // MyGroupsView mengembalikan `{"status": "success", "data": [...]}`; envelope
    // dibuka ApiClient, jadi di sini diharapkan List. Map ber-`results` hanya
    // untuk kompatibilitas bila backend kelak memaginasi.
    final data = response is List
        ? response
        : response is Map<String, dynamic>
            ? response['results']
            : null;
    if (data is! List) {
      throw ApiException(
        statusCode: 500,
        code: 'PARSING_ERROR',
        message: 'Format respons daftar grup tidak dikenali.',
      );
    }
    return data
        .whereType<Map<String, dynamic>>()
        .map(FamilyGroupDto.fromJson)
        .whereType<FamilyGroupDto>()
        .toList();
  }

  Future<List<String>> myGroupIds() async =>
      (await myGroups()).map((g) => g.id).toList();

  /// Membuat grup baru; pemanggil menjadi admin.
  Future<FamilyGroupDto> createGroup(String name) async {
    final response = await _api.post(
      ApiConfig.familyGroups,
      requiresAuth: true,
      body: {'name': name.trim()},
    );
    final dto = response is Map<String, dynamic>
        ? FamilyGroupDto.fromJson(response)
        : null;
    if (dto == null) {
      throw ApiException(
        statusCode: 500,
        code: 'PARSING_ERROR',
        message: 'Format respons grup tidak dikenali.',
      );
    }
    return dto;
  }

  Future<List<FamilyMemberDto>> members(String groupId) async {
    final response = await _api.get(
      ApiConfig.familyGroupMembers(groupId),
      requiresAuth: true,
    );
    final data = response is Map<String, dynamic> ? response['members'] : null;
    if (data is! List) return const [];
    return data
        .whereType<Map<String, dynamic>>()
        .map(FamilyMemberDto.fromJson)
        .whereType<FamilyMemberDto>()
        .toList();
  }

  /// Undangan masuk (belum dijawab) dan undangan terkirim yang masih menunggu.
  Future<
      ({
        List<FamilyInvitationDto> incoming,
        List<FamilyInvitationDto> sent,
      })> invitations() async {
    final response = await _api.get(
      ApiConfig.familyInvitations,
      requiresAuth: true,
    );
    if (response is! Map<String, dynamic>) {
      return (
        incoming: <FamilyInvitationDto>[],
        sent: <FamilyInvitationDto>[],
      );
    }
    final List<FamilyInvitationDto> incoming =
        _parseInvitations(response['incoming']);
    final List<FamilyInvitationDto> sent = _parseInvitations(response['sent']);
    return (incoming: incoming, sent: sent);
  }

  /// Mengubah list mentah menjadi daftar undangan yang valid.
  static List<FamilyInvitationDto> _parseInvitations(dynamic raw) {
    if (raw is! List<dynamic>) return <FamilyInvitationDto>[];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(FamilyInvitationDto.fromJson)
        .whereType<FamilyInvitationDto>()
        .toList();
  }

  /// Mengundang satu akun berdasarkan ID SIGAP. Hanya admin grup yang berhak.
  Future<FamilyInvitationDto> invite({
    required String groupId,
    required String userId,
  }) async {
    final response = await _api.post(
      ApiConfig.familyGroupInvitations(groupId),
      requiresAuth: true,
      body: {'user_id': userId.trim()},
    );
    final dto = response is Map<String, dynamic>
        ? FamilyInvitationDto.fromJson(response)
        : null;
    if (dto == null) {
      throw ApiException(
        statusCode: 500,
        code: 'PARSING_ERROR',
        message: 'Format respons undangan tidak dikenali.',
      );
    }
    return dto;
  }

  Future<void> respond(String invitationId, {required bool accept}) async {
    await _api.post(
      ApiConfig.familyInvitationRespond(invitationId),
      requiresAuth: true,
      body: {'action': accept ? 'accept' : 'decline'},
    );
  }

  Future<void> cancelInvitation(String groupId, String invitationId) async {
    await _api.delete(
      ApiConfig.familyInvitationCancel(groupId, invitationId),
      requiresAuth: true,
    );
  }

  /// Menyimpan alias **milik pemanggil** untuk anggota lain. String kosong
  /// menghapus alias dan mengembalikan tampilan ke nama akun.
  Future<void> setAlias({
    required String groupId,
    required String userId,
    required String alias,
  }) async {
    await _api.put(
      ApiConfig.familyMemberAlias(groupId, userId),
      requiresAuth: true,
      body: {'alias': alias.trim()},
    );
  }

  /// Status terakhir **pemanggil** di grup ini, atau ``null`` bila belum ada.
  Future<FamilyStatusAck?> myStatus(String groupId) async {
    final response = await _api.get(
      ApiConfig.familyGroupStatus(groupId),
      requiresAuth: true,
    );
    if (response is! Map<String, dynamic>) {
      throw ApiException(
        statusCode: 500,
        code: 'PARSING_ERROR',
        message: 'Format respons status tidak dikenali.',
      );
    }
    return FamilyStatusAck.fromJson(response);
  }

  /// Mengirim status ke satu grup tujuan. Pesan sukses hanya ditampilkan
  /// setelah server mengonfirmasi — kegagalan **dilempar**, bukan dianggap
  /// terkirim.
  Future<FamilyStatusAck> shareStatus({
    required String groupId,
    required String status,
    String message = '',
    bool shareLocation = false,
    String? locationNote,
    double? latitude,
    double? longitude,
  }) async {
    final body = <String, dynamic>{
      'status': status,
      'message': message,
      'share_location': shareLocation,
    };
    if (shareLocation && latitude != null && longitude != null) {
      if(locationNote!=null) body['location_note']=locationNote;
      body['latitude'] = latitude;
      body['longitude'] = longitude;
    }
    final response = await _api.post(
      ApiConfig.familyGroupStatus(groupId),
      requiresAuth: true,
      body: body,
    );
    final ack = response is Map<String, dynamic>
        ? FamilyStatusAck.fromJson(response)
        : null;
    if (ack == null || ack.reportedAt == null) {
      throw ApiException(
        statusCode: 500,
        code: 'PARSING_ERROR',
        message: 'Server tidak mengonfirmasi status yang dikirim.',
      );
    }
    return ack;
  }
}

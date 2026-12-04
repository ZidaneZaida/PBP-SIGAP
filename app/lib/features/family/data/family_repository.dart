import '../../../core/network/api_client.dart';
import '../../../core/network/api_config.dart';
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

  Future<List<String>> myGroupIds() async {
    final response = await _api.get(ApiConfig.familyGroups, requiresAuth: true);
    return _asList(response)
        .map((item) => item['id']?.toString() ?? '')
        .where((id) => id.isNotEmpty)
        .toList();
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

  static List<Map<String, dynamic>> _asList(dynamic response) {
    if (response is List) {
      return response.whereType<Map<String, dynamic>>().toList();
    }
    if (response is Map<String, dynamic>) {
      final results = response['results'];
      if (results is List) {
        return results.whereType<Map<String, dynamic>>().toList();
      }
    }
    return const [];
  }
}

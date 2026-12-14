/// Konfigurasi URL dan Endpoint API Backend SIGAP.
class ApiConfig {
  /// Base URL backend.
  ///
  /// Default mengarah ke deployment Vercel agar APK rilis langsung tersambung.
  /// Untuk pengembangan lokal, override saat build/run:
  /// `--dart-define=API_BASE_URL=http://127.0.0.1:8000`
  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://pbp-sigap.vercel.app',
  );

  /// API key CARTO Basemaps, diisi saat build:
  /// `--dart-define=MAP_TILE_KEY=...`. Tidak disimpan di repo.
  static const String mapTileKey = String.fromEnvironment('MAP_TILE_KEY');

  /// True bila peta memakai tile CARTO (key tersedia).
  static bool get usesCartoTiles => mapTileKey.isNotEmpty;

  /// Template URL tile peta untuk `TileLayer`.
  ///
  /// Dengan key: CARTO Voyager (layak untuk pameran/produksi). Tanpa key:
  /// server OSM publik agar build dev dan `flutter test` tetap jalan.
  // ponytail: OSM publik hanya untuk dev/uji kecil (Tile Usage Policy OSM);
  // build pameran wajib memakai MAP_TILE_KEY.
  static String get mapTileUrl => usesCartoTiles
      ? 'https://basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}.png?key=$mapTileKey'
      : 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

  /// Teks atribusi wajib sesuai sumber tile yang aktif.
  static String get mapAttribution => usesCartoTiles
      ? '© OpenStreetMap contributors, © CARTO'
      : '© OpenStreetMap contributors';

  /// Identitas aplikasi yang dikirim ke server tile (header User-Agent).
  static const String mapUserAgentPackage = 'id.sigap.padang.siaga';

  // Halaman legal publik (dibuka di browser)
  static const String privacyUrl = '$baseUrl/privacy/';
  static const String termsUrl = '$baseUrl/terms/';
  static const String accountDeletionUrl = '$baseUrl/account-deletion/';

  // Auth endpoints
  static const String register = '/api/auth/register/';
  static const String login = '/api/auth/login/';
  static const String refresh = '/api/auth/token/refresh/';
  static const String logout = '/api/auth/logout/';
  static const String passwordReset = '/api/auth/password/reset/';
  static const String passwordChange = '/api/auth/password/change/';
  static const String me = '/api/me/';
  static const String uploadPhoto = '/api/me/upload-photo/';
  static const String preferences = '/api/me/preferences/';
  static const String deviceToken = '/api/me/device-token/';

  // Public & Content endpoints
  static const String health = '/api/health/';
  static const String alertsLatest = '/api/alerts/latest/';
  static const String alerts = '/api/alerts/';
  static const String assistancePoints = '/api/assistance-points/';
  static const String guides = '/api/guides/';
  static const String emergencyContacts = '/api/emergency-contacts/';
  static const String news = '/api/news/';
  static const String dashboard = '/api/dashboard/';
  static const String riskZones = '/api/map/risk-zones/';
  static const String tsunamiShelters = '/api/shelters/tsunami/';

  // Family endpoints
  /// Buat grup (POST). Membaca daftar grup memakai [familyMyGroups].
  static const String familyGroups = '/api/family/groups/';
  static const String familyMyGroups = '/api/family/my-groups/';
  static const String familyJoin = '/api/family/join/';
  static const String familyInvitations = '/api/family/invitations/';

  /// Undangan berbasis ID SIGAP (admin grup mengundang satu akun).
  static String familyGroupMembers(String groupId) =>
      '/api/family/groups/$groupId/members/';
  static String familyGroupInvitations(String groupId) =>
      '/api/family/groups/$groupId/invitations/';
  static String familyInvitationCancel(String groupId, String invitationId) =>
      '/api/family/groups/$groupId/invitations/$invitationId/';
  static String familyInvitationRespond(String invitationId) =>
      '/api/family/invitations/$invitationId/respond/';

  /// Alias pribadi: bagaimana pemanggil memanggil anggota lain.
  static String familyMemberAlias(String groupId, String userId) =>
      '/api/family/groups/$groupId/alias/$userId/';

  /// Status keselamatan grup: baca status sendiri (GET) dan kirim (POST).
  static String familyGroupStatus(String groupId) =>
      '/api/family/groups/$groupId/status/';

  // SIGAP-Vision / Damage Assessment endpoints (Revisi Zidan v2.1-Finalized)
  static const String damageReports = '/api/damage-reports/';
  static const String myDamageReports = '/api/damage-reports/my/';
  static const String damageReportsHeatmap = '/api/damage-reports/heatmap/';
}


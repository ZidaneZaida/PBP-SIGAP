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

  // Auth endpoints
  static const String register = '/api/auth/register/';
  static const String login = '/api/auth/login/';
  static const String refresh = '/api/auth/token/refresh/';
  static const String logout = '/api/auth/logout/';
  static const String me = '/api/me/';
  static const String preferences = '/api/me/preferences/';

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
  static const String familyGroups = '/api/family/groups/';
  static const String familyJoin = '/api/family/join/';

  // SIGAP-Vision / Damage Assessment endpoints (Revisi Zidan v2.1-Finalized)
  static const String damageReports = '/api/damage-reports/';
  static const String myDamageReports = '/api/damage-reports/my/';
  static const String damageReportsHeatmap = '/api/damage-reports/heatmap/';
}


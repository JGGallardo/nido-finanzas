import 'transport.dart' show browserOrigin;

class ApiConfig {
  static const baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: '',
  );
  static String get resolvedBaseUrl => baseUrl.isNotEmpty
      ? baseUrl
      : '${browserOrigin ?? 'http://localhost:3000'}/api/v1';
  static const syncEnabled = bool.fromEnvironment(
    'SYNC_ENABLED',
    defaultValue: false,
  );
  static const redirectToServer = bool.fromEnvironment(
    'REDIRECT_TO_SERVER',
    defaultValue: false,
  );
}

/// Compile-time environment configuration for BeeTracker.
///
/// Values are injected at build time via `--dart-define` or
/// `--dart-define-from-file=.env`. Real credentials must never be hardcoded.
class AppEnv {
  AppEnv._();

  static const String appEnv = String.fromEnvironment(
    'APP_ENV',
    defaultValue: 'production',
  );

  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://beetracker-api.vercel.app',
  );

  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');

  static const String supabaseAnonKey =
      String.fromEnvironment('SUPABASE_ANON_KEY');

  static const String supabaseStorageBucket = String.fromEnvironment(
    'SUPABASE_STORAGE_BUCKET',
    defaultValue: 'beetracker-backups',
  );

  static const String defaultCurrency = String.fromEnvironment(
    'DEFAULT_CURRENCY',
    defaultValue: 'INR',
  );

  static bool get hasApiBaseUrl => _isValidHttpsUrl(apiBaseUrl);

  static bool get hasSupabaseDefaults =>
      supabaseUrl.isNotEmpty &&
      supabaseAnonKey.isNotEmpty &&
      _isValidHttpsUrl(supabaseUrl);

  static bool get isDevelopment => appEnv == 'development';

  static String get apiHost => Uri.tryParse(apiBaseUrl)?.host ?? '';

  static String get supabaseHost => Uri.tryParse(supabaseUrl)?.host ?? '';

  /// Validates compile-time environment configuration without ever exposing keys.
  /// Returns a list of human-readable issues; empty means configuration is valid.
  static List<String> validateStartupConfig() {
    final issues = <String>[];
    if (!_isValidHttpsUrl(apiBaseUrl)) {
      issues.add('API base URL is empty or not HTTPS.');
    } else if (!isDevelopment && _isLocalHost(apiHost)) {
      issues.add('API base URL points to a local host ($apiHost) in $appEnv.');
    }
    if (supabaseUrl.isEmpty) {
      issues.add('Supabase URL was not provided at build time.');
    } else if (!_isValidHttpsUrl(supabaseUrl)) {
      issues.add('Supabase URL is not HTTPS.');
    } else if (!isDevelopment && _isLocalHost(supabaseHost)) {
      issues.add(
          'Supabase URL points to a local host ($supabaseHost) in $appEnv.');
    }
    if (supabaseAnonKey.isEmpty) {
      issues.add('Supabase anon key was not provided at build time.');
    }
    return issues;
  }

  static bool _isLocalHost(String host) {
    final h = host.toLowerCase();
    return h == 'localhost' ||
        h == '127.0.0.1' ||
        h == '10.0.2.2' ||
        h.endsWith('.local');
  }

  static bool _isValidHttpsUrl(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return false;
    return uri.scheme == 'https';
  }
}

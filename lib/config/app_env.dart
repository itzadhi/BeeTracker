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

  static bool _isValidHttpsUrl(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return false;
    return uri.scheme == 'https';
  }
}

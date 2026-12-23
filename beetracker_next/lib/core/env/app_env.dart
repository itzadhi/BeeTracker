/// Compile-time environment configuration loaded via `--dart-define-from-file`.
/// Only public client values belong here; service-role keys never ship in APKs.
final class AppEnv {
  const AppEnv._({
    required this.appEnv,
    required this.apiBaseUrl,
    required this.defaultCurrency,
    required this.supabaseUrl,
    required this.supabaseAnonKey,
    required this.supabaseStorageBucket,
    required this.googleWebClientId,
  });

  final String appEnv;
  final String apiBaseUrl;
  final String defaultCurrency;
  final String supabaseUrl;
  final String supabaseAnonKey;
  final String supabaseStorageBucket;
  final String googleWebClientId;

  static const String _rawAppEnv = String.fromEnvironment(
    'APP_ENV',
    defaultValue: 'dev',
  );
  static const String _rawApiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://beetracker-api.vercel.app',
  );
  static const String _rawDefaultCurrency = String.fromEnvironment(
    'DEFAULT_CURRENCY',
    defaultValue: 'INR',
  );
  static const String _rawSupabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String _rawSupabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
  );
  static const String _rawStorageBucket = String.fromEnvironment(
    'SUPABASE_STORAGE_BUCKET',
    defaultValue: 'beetracker-backups',
  );
  static const String _rawGoogleWebClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
  );

  bool get isDev => appEnv == 'dev';
  bool get isProd => appEnv == 'prod';

  static AppEnv? _cached;

  /// Validates all required environment variables at startup.
  /// Throws a descriptive [StateError] on missing or malformed values.
  static AppEnv load() {
    final existing = _cached;
    if (existing != null) return existing;

    final env = _rawAppEnv.trim().toLowerCase();
    if (env != 'dev' && env != 'prod') {
      throw StateError('Invalid APP_ENV "$env". Expected "dev" or "prod".');
    }

    final apiBase = _requireHttpsUri('API_BASE_URL', _rawApiBaseUrl);
    final supaUrl = _requireHttpsUri('SUPABASE_URL', _rawSupabaseUrl);

    final anonKey = _rawSupabaseAnonKey.trim();
    if (anonKey.isEmpty) {
      throw StateError(
        'Missing SUPABASE_ANON_KEY. Pass --dart-define-from-file=env/dev.json.',
      );
    }

    final currency = _rawDefaultCurrency.trim().toUpperCase();
    if (currency != 'INR') {
      throw StateError(
        'Invalid DEFAULT_CURRENCY "$currency". BeeTracker requires "INR".',
      );
    }

    final bucket = _rawStorageBucket.trim();
    if (bucket.isEmpty) {
      throw StateError('Missing SUPABASE_STORAGE_BUCKET.');
    }

    final loaded = AppEnv._(
      appEnv: env,
      apiBaseUrl: apiBase,
      defaultCurrency: currency,
      supabaseUrl: supaUrl,
      supabaseAnonKey: anonKey,
      supabaseStorageBucket: bucket,
      googleWebClientId: _rawGoogleWebClientId.trim(),
    );
    _cached = loaded;
    return loaded;
  }

  /// Creates an explicit [AppEnv] instance for unit and widget tests.
  static AppEnv forTesting({
    String appEnv = 'dev',
    String apiBaseUrl = 'https://beetracker-api.vercel.app',
    String defaultCurrency = 'INR',
    String supabaseUrl = 'https://example.supabase.co',
    String supabaseAnonKey = 'test-anon-key',
    String supabaseStorageBucket = 'beetracker-backups',
    String googleWebClientId = '',
  }) {
    final tested = AppEnv._(
      appEnv: appEnv,
      apiBaseUrl: apiBaseUrl,
      defaultCurrency: defaultCurrency,
      supabaseUrl: supabaseUrl,
      supabaseAnonKey: supabaseAnonKey,
      supabaseStorageBucket: supabaseStorageBucket,
      googleWebClientId: googleWebClientId,
    );
    _cached = tested;
    return tested;
  }

  static String _requireHttpsUri(String name, String raw) {
    final trimmed = raw.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.isEmpty) {
      throw StateError(
        'Missing $name. Pass --dart-define-from-file=env/dev.json.',
      );
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      throw StateError('Invalid $name: must be a valid https:// URL.');
    }
    return trimmed;
  }
}

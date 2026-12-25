import 'dart:convert';

import 'package:flutter_cloud_sync/flutter_cloud_sync.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/app_env.dart';
import '../system/logger_service.dart';

/// Ensures BeeTracker defaults to full Supabase cloud sync backed by the
/// BeeTracker Vercel API runtime (`AppEnv.apiBaseUrl`) on first launch.
class DefaultCloudBootstrap {
  DefaultCloudBootstrap._();

  static const _kActiveTypeKey = 'cloud_active_type';

  static Future<void> ensureDefaultCloudConfigured() async {
    try {
      final configIssues = AppEnv.validateStartupConfig();
      if (configIssues.isNotEmpty) {
        logger.warning(
          'CloudBootstrap',
          'Startup config check: ${configIssues.join(' ')}',
        );
      }

      final prefs = await SharedPreferences.getInstance();
      final existingType = prefs.getString(_kActiveTypeKey);
      // Respect explicit user choice if already configured to a cloud backend.
      if (existingType != null &&
          existingType.isNotEmpty &&
          existingType != 'local') {
        return;
      }

      var supabaseUrl = AppEnv.supabaseUrl;
      var supabaseAnonKey = AppEnv.supabaseAnonKey;
      var bucket = AppEnv.supabaseStorageBucket;

      if (supabaseUrl.isEmpty || supabaseAnonKey.isEmpty) {
        final remote = await _fetchConfigFromApi();
        if (remote != null) {
          supabaseUrl = remote.url;
          supabaseAnonKey = remote.anonKey;
          bucket = remote.bucket;
        }
      }

      if (supabaseUrl.isEmpty || supabaseAnonKey.isEmpty) {
        logger.warning(
          'CloudBootstrap',
          'Supabase config unavailable after build-time and remote lookup (apiHost=${AppEnv.apiHost})',
        );
        return;
      }

      final config = CloudServiceConfig(
        type: CloudBackendType.supabase,
        name: 'BeeTracker Cloud',
        supabaseUrl: supabaseUrl,
        supabaseAnonKey: supabaseAnonKey,
        supabaseBucket: bucket,
      );
      await CloudServiceStore().saveAndActivate(config);
      final host = Uri.tryParse(supabaseUrl)?.host ?? 'unknown';
      logger.info(
        'CloudBootstrap',
        'Default Wave Tracker Supabase cloud activated (host=$host)',
      );
    } catch (e, st) {
      logger.warning('CloudBootstrap', 'Default cloud bootstrap skipped: $e', st);
    }
  }

  static Future<({String url, String anonKey, String bucket})?>
      _fetchConfigFromApi() async {
    if (!AppEnv.hasApiBaseUrl) return null;
    try {
      final uri = Uri.parse('${AppEnv.apiBaseUrl}/v1/config');
      final response =
          await http.get(uri).timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final url = (data['supabaseUrl'] as String?)?.trim() ?? '';
      final anonKey = (data['supabaseAnonKey'] as String?)?.trim() ?? '';
      final bucket =
          (data['storageBucket'] as String?)?.trim() ?? 'beetracker-backups';
      if (url.isEmpty || anonKey.isEmpty) return null;
      return (url: url, anonKey: anonKey, bucket: bucket);
    } catch (e) {
      logger.warning('CloudBootstrap', 'Remote config fetch failed: $e');
      return null;
    }
  }
}

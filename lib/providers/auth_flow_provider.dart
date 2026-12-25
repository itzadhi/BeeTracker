import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as s;

import '../services/cloud/account_isolation_service.dart';
import '../services/system/logger_service.dart';
import '../services/ui/avatar_service.dart';
import 'avatar_providers.dart';
import 'database_providers.dart';
import 'sync_providers.dart';
import 'theme_providers.dart';

class AuthProfileStatus {
  const AuthProfileStatus({
    required this.userId,
    required this.displayName,
    required this.hasAvatar,
    required this.needsName,
    required this.needsAvatar,
  });

  final String userId;
  final String displayName;
  final bool hasAvatar;
  final bool needsName;
  final bool needsAvatar;

  bool get needsOnboarding => needsName || needsAvatar;
}

String onboardingCompletedKey(String userId) => 'onboarding_completed_$userId';

final lastSyncedUserIdProvider = StateProvider<String?>((ref) => null);

s.SupabaseClient? _trySupabase() {
  try {
    return s.Supabase.instance.client;
  } catch (_) {
    return null;
  }
}

/// Single source of truth for post-auth profile hydration and onboarding gating.
final authProfileBootstrapProvider =
    FutureProvider<AuthProfileStatus?>((ref) async {
  final cloudUser = await ref.watch(currentAuthUserProvider.future);
  if (cloudUser == null) return null;

  final switched = await AccountIsolationService.ensureIsolatedForUser(
    ref.read(databaseProvider),
    cloudUser.id,
  );
  if (switched) {
    runApplyingFromServer(() {
      ref.read(displayNameProvider.notifier).state = '';
    });
    ref.read(avatarRefreshProvider.notifier).state++;
  }

  final prefs = await SharedPreferences.getInstance();
  final doneKey = onboardingCompletedKey(cloudUser.id);
  final alreadyCompletedLocally = prefs.getBool(doneKey) ?? false;

  final client = _trySupabase();
  final supaUser = client?.auth.currentUser;
  final meta = supaUser?.userMetadata ?? const <String, dynamic>{};
  final completedInMeta = meta['onboarding_completed'] == true;

  String? profileName;
  String? profileAvatarUrl;
  String? profileThemeMode;
  var completedOnServer = false;

  if (client != null && supaUser != null) {
    try {
      final row = await client
          .from('profiles')
          .select('display_name, avatar_url, theme_mode, onboarding_completed, onboarding_completed_at')
          .eq('id', supaUser.id)
          .maybeSingle();
      if (row != null) {
        profileName = (row['display_name'] as String?)?.trim();
        profileAvatarUrl = (row['avatar_url'] as String?)?.trim();
        profileThemeMode = (row['theme_mode'] as String?)?.trim();
        completedOnServer = row['onboarding_completed'] == true ||
            (row['onboarding_completed_at'] as String?)?.isNotEmpty == true;
      } else {
        final fallbackName =
            (meta['display_name'] ?? meta['full_name'] ?? meta['name'])
                ?.toString()
                .trim();
        final fallbackAvatar =
            (meta['avatar_url'] ?? meta['picture'])?.toString().trim();
        await client.from('profiles').upsert({
          'id': supaUser.id,
          if (fallbackName != null && fallbackName.isNotEmpty)
            'display_name': fallbackName,
          if (fallbackAvatar != null && fallbackAvatar.isNotEmpty)
            'avatar_url': fallbackAvatar,
        });
        profileName = fallbackName;
        profileAvatarUrl = fallbackAvatar;
      }
    } catch (e, st) {
      logger.warning(
          'AuthFlow', 'Failed to load/create profile for ${supaUser.id}: $e', st);
    }
  }

  final metaName =
      (meta['display_name'] ?? meta['full_name'] ?? meta['name'])
          ?.toString()
          .trim();
  final localName = prefs.getString('displayName')?.trim();
  final resolvedName = (profileName != null && profileName.isNotEmpty)
      ? profileName
      : (metaName != null && metaName.isNotEmpty)
          ? metaName
          : (localName ?? '');

  if (resolvedName.isNotEmpty &&
      ref.read(displayNameProvider) != resolvedName) {
    runApplyingFromServer(() {
      ref.read(displayNameProvider.notifier).state = resolvedName;
    });
    await prefs.setString('displayName', resolvedName);
  }

  if (profileThemeMode != null && profileThemeMode.isNotEmpty) {
    final parsed = parseThemeMode(profileThemeMode);
    if (ref.read(themeModeProvider) != parsed) {
      runApplyingFromServer(() {
        ref.read(themeModeProvider.notifier).state = parsed;
      });
      await prefs.setString('themeMode', serializeThemeMode(parsed));
    }
  }

  var hasAvatar = (await AvatarService.getAvatarPath()) != null;
  if (!hasAvatar) {
    final photoUrl = (profileAvatarUrl != null &&
            profileAvatarUrl.startsWith('http'))
        ? profileAvatarUrl
        : (meta['avatar_url'] ?? meta['picture'])?.toString().trim();
    if (photoUrl != null && photoUrl.startsWith('http')) {
      try {
        final res = await http
            .get(Uri.parse(photoUrl))
            .timeout(const Duration(seconds: 6));
        if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
          final saved = await AvatarService.saveAvatarFromBytes(
            res.bodyBytes,
            extension: '.jpg',
          );
          if (saved != null) {
            hasAvatar = true;
            ref.read(avatarRefreshProvider.notifier).state++;
          }
        }
      } catch (e) {
        logger.warning('AuthFlow', 'Failed to fetch avatar URL: $e');
      }
    }
  }

  final isCompleted =
      completedOnServer || alreadyCompletedLocally || completedInMeta;
  final needsName = resolvedName.isEmpty;
  final needsAvatar = !isCompleted && !hasAvatar;

  if (!needsName && !needsAvatar && !alreadyCompletedLocally) {
    await prefs.setBool(doneKey, true);
  }

  return AuthProfileStatus(
    userId: cloudUser.id,
    displayName: resolvedName,
    hasAvatar: hasAvatar,
    needsName: needsName,
    needsAvatar: needsAvatar,
  );
});

Future<void> markOnboardingProfileComplete(
  WidgetRef ref, {
  required String userId,
  required String displayName,
}) async {
  final trimmed = displayName.trim();
  final prefs = await SharedPreferences.getInstance();
  if (trimmed.isNotEmpty) {
    await prefs.setString('displayName', trimmed);
    ref.read(displayNameProvider.notifier).state = trimmed;
  }
  await prefs.setBool(onboardingCompletedKey(userId), true);

  final client = _trySupabase();
  final supaUser = client?.auth.currentUser;
  if (client != null && supaUser != null) {
    try {
      await client.auth.updateUser(
        s.UserAttributes(data: {
          if (trimmed.isNotEmpty) 'display_name': trimmed,
          'onboarding_completed': true,
        }),
      );
    } catch (e) {
      logger.warning('AuthFlow', 'Failed to update auth metadata: $e');
    }
    try {
      await client.from('profiles').upsert({
        'id': supaUser.id,
        if (trimmed.isNotEmpty) 'display_name': trimmed,
        'onboarding_completed': true,
        'onboarding_completed_at': DateTime.now().toUtc().toIso8601String(),
      });
    } catch (e) {
      logger.warning('AuthFlow', 'Failed to upsert profile row: $e');
    }
  }

  ref.invalidate(authProfileBootstrapProvider);
}

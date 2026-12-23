import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    hide GlobalMaterialLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/theme/app_theme.dart';
import '../core/theme/theme_controller.dart';
import '../core/utils/app_logger.dart';
import '../features/auth/presentation/auth_controller.dart';
import 'app_router.dart';

class BeeApp extends ConsumerStatefulWidget {
  const BeeApp({super.key});

  @override
  ConsumerState<BeeApp> createState() => _BeeAppState();
}

class _BeeAppState extends ConsumerState<BeeApp> {
  final Set<String> _handledAuthCodes = <String>{};
  StreamSubscription<Uri>? _linkSub;

  @override
  void initState() {
    super.initState();
    _initDeepLinks();
  }

  @override
  void dispose() {
    unawaited(_linkSub?.cancel());
    super.dispose();
  }

  void _initDeepLinks() {
    final appLinks = AppLinks();
    unawaited(
      appLinks.getInitialLink().then((uri) {
        if (uri != null) unawaited(_handleUri(uri));
      }),
    );
    _linkSub = appLinks.uriLinkStream.listen((uri) {
      unawaited(_handleUri(uri));
    });
  }

  Future<void> _handleUri(Uri uri) async {
    if (uri.scheme != 'beetracker' || uri.host != 'auth-callback') return;
    final code = uri.queryParameters['code'];
    if (code != null && code.isNotEmpty) {
      if (_handledAuthCodes.contains(code)) return;
      _handledAuthCodes.add(code);
    }

    final auth = Supabase.instance.client.auth;
    if (auth.currentSession == null) {
      for (var i = 0; i < 6 && auth.currentSession == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 80));
      }
    }
    if (auth.currentSession == null) {
      try {
        await auth.getSessionFromUrl(uri);
      } catch (e) {
        if (auth.currentSession == null) {
          AppLogger.warning('DeepLink', 'Auth callback failed: $e');
          return;
        }
      }
    }
    if (mounted) {
      await ref.read(authControllerProvider.notifier).hydrateSession();
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(themeModeProvider);
    final router = ref.watch(appRouterProvider);

    return MaterialApp.router(
      title: 'BeeTracker',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      routerConfig: router,
      supportedLocales: const [Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
    );
  }
}

import 'package:beecount_ui/beecount_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_cloud_sync/flutter_cloud_sync.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    hide GlobalCupertinoLocalizations, GlobalMaterialLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'skins/premium_skins.dart';
import 'pages/auth/bindings/login_2fa_challenge_view.dart';
import 'theme.dart';
import 'providers.dart';
import 'providers/font_scale_provider.dart';
import 'utils/app_localizations_resolver.dart';
import 'providers/cloud_mode_providers.dart';
import 'utils/notification_factory.dart';
import 'pages/auth/splash_page.dart';
import 'pages/auth/login_page.dart';
import 'pages/auth/signup_onboarding_page.dart';
import 'pages/main/home/bindings/home_startup_gate.dart';
import 'pages/auth/welcome_page.dart';
import 'pages/auth/app_lock_screen.dart';
import 'providers/auth_flow_provider.dart';
import 'providers/auth_state_machine.dart';
import 'providers/security_providers.dart';
import 'services/system/reminder_monitor_service.dart';
import 'providers/credit_card_reminder_providers.dart';
import 'services/platform/screenshot_monitor_service.dart';
import 'services/platform/image_share_handler_service.dart';
import 'services/platform/app_link_service.dart';
import 'services/cloud/default_cloud_bootstrap.dart';
import 'services/system/logger_service.dart';
import 'l10n/app_localizations.dart';
import 'widget/widget_manager.dart';
import 'package:home_widget/home_widget.dart';
import 'package:app_links/app_links.dart';
import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Global navigator key — used by the service layer (which lacks a BuildContext) to push routes.
/// Current purpose: Pops [Login2FAChallengeView] when BeeCount Cloud login returns requires_2fa.
final GlobalKey<NavigatorState> globalNavigatorKey =
    GlobalKey<NavigatorState>();

Future<void> main() => runBeeCount();

Future<void> runBeeCount({PremiumSkins? premiumSkins}) async {
  WidgetsFlutterBinding.ensureInitialized();

  // Edge-to-edge: Let Flutter draw content (PrimaryHeader/skins) under the status bar,
  // rather than requesting the system to tint the status bar — the latter is ignored
  // by some OEMs (Huawei EMUI/HarmonyOS), preventing the header background from 
  // extending into the status bar. iOS uses full-screen layout by default and is unaffected.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  // Initialize logging system (ensures native log bridging is ready)
  logger.info('App', 'App started, logging system initialized');
  debugPrint('📱 LoggerService initialized');

  // Initialize time zone (must be before notification service to fix iOS notification issues)
  try {
    NotificationFactory.initializeTimeZone();
  } catch (e) {
    debugPrint('⚠️  Time zone initialization failed (may be running on an unsupported platform): $e');
  }

  // Configure iOS App Group (required for sharing data between widget and main app)
  try {
    if (Platform.isIOS) {
      await HomeWidget.setAppGroupId('group.com.beetracker.app');
    }
  } catch (e) {
    debugPrint('⚠️  HomeWidget plugin initialization failed (may be running on an unsupported platform): $e');
  }

  // Initialize notification service
  try {
    final notificationUtil = NotificationFactory.getInstance();
    await notificationUtil.initialize();
  } catch (e) {
    debugPrint('⚠️  Notification service initialization failed (may be running on an unsupported platform): $e');
  }

  // Restore user's bookkeeping reminder settings (critical fix: automatically restore reminders after app restart)
  await _restoreUserReminder();

  // Start reminder monitoring service (listens to app lifecycle and automatically recovers lost reminders)
  try {
    ReminderMonitorService().startMonitoring();
  } catch (e) {
    debugPrint('⚠️  Reminder monitoring service startup failed (may be running on an unsupported platform): $e');
  }

  // Ensure BeeTracker defaults to full Supabase cloud backed by Vercel API
  await DefaultCloudBootstrap.ensureDefaultCloudConfigured();

  // Pre-load saved theme mode and primary color before runApp so the first
  // frame never flashes the wrong theme on launch.
  final startupPrefs = await SharedPreferences.getInstance();
  final initialThemeMode =
      parseThemeMode(startupPrefs.getString('themeMode'));
  final savedPrimary = startupPrefs.getInt('primaryColor');
  final initialPrimary =
      (savedPrimary != null && savedPrimary != 0xFFF8C91C)
          ? Color(savedPrimary)
          : BeeTheme.accentPurple;

  // Create global ProviderContainer (needs to be created before recurring transaction generation because repositoryProvider is required)
  final container = ProviderContainer(
    overrides: [
      themeModeProvider.overrideWith((_) => initialThemeMode),
      primaryColorProvider.overrideWith((_) => initialPrimary),
      if (premiumSkins != null)
        premiumSkinsProvider.overrideWith((_) => premiumSkins),
    ],
  );

  listenForAppWidgetUpdates(container);

  // Initialize app mode (must be done before generating recurring transactions to ensure the correct mode)
  // Read directly from SharedPreferences and set to appModeProvider
  await _initializeAppMode(container);

  // Note: No longer generating recurring transactions on startup
  // Recurring transaction generation has been moved to appSplashInitProvider (executed after the database is fully initialized)
  // await _generatePendingRecurringTransactions(container);

  // Restore credit card repayment reminders
  try {
    final repo = container.read(repositoryProvider);
    await CreditCardReminderService.restoreAllReminders(
      getCreditCardAccounts: () => repo.getCreditCardAccounts(),
    );
  } catch (e) {
    // Fail silently, does not affect startup
  }

  // [Deleted] v1.15.0 Account independent migration & v2.7.1 Transfer category migration
  // All active users have completed it, Drift onUpgrade has covered relevant schema changes
  // Hardcoding SQL to rebuild tables would cause new fields to be lost (such as sort_order), so it is removed

  // Register widget interaction callback
  try {
    await WidgetManager.registerCallback();
  } catch (e) {
    logger.warning('App', 'Widget callback registration failed (may be running on an unsupported platform): $e');
  }

  // Restore screenshot automatic recognition settings (Android only), passing container
  await _restoreScreenshotMonitor(container);

  // Initialize image sharing handler service (Android only)
  if (Platform.isAndroid) {
    _setupImageShareHandler(container);
  }

  // Start URL listener (for shortcuts / AppLink automatic bookkeeping)
  _setupUrlListener(container);

  // Register BeeCount Cloud 2FA challenge handler. When server returns requires_2fa=true,
  // the service layer calls this handler to pop up Login2FAChallengeDialog for the user to enter the code.
  // If verification fails, stay in the dialog to display the error locally; close only on successful verification / user cancellation. See .docs/2fa-design.md for details.
  BeeCountCloudProvider.globalTwoFactorHandler = (request) async {
    final ctx = globalNavigatorKey.currentContext;
    if (ctx == null) {
      // Extreme scenario: cloud auth triggered before navigator is attached, can only be considered canceled
      return false;
    }
    return await Login2FAChallengeDialog.show(ctx, request);
  };

  // Start one-time disk orphan file GC (attachments / attachment_thumbs / custom_icons),
  // cleaning up files left over from historical versions. SharedPreferences flag ensures it runs only once. Asynchronous in the background,
  // failure is non-fatal.
  unawaited(_runOrphanFileGcOnce(container));

  runApp(UncontrolledProviderScope(
    container: container,
    child: const MainApp(),
  ));
}

/// Restore bookkeeping reminders previously set by the user
///
/// Problem scenarios:
/// - When the app is killed by the system, notification tasks are lost
/// - When the app is updated, notification tasks are cleared
/// - After phone reboot, notification tasks need to be re-configured
///
/// Solution:
/// - Check if the user has enabled reminders when the app starts
/// - If enabled, re-configure the notification tasks
Future<void> _restoreUserReminder() async {
  try {
    debugPrint('🔄 Checking and restoring bookkeeping reminders...');
    final prefs = await SharedPreferences.getInstance();
    final isEnabled = prefs.getBool('reminder_enabled') ?? false;

    if (isEnabled) {
      final hour = prefs.getInt('reminder_hour') ?? 21;
      final minute = prefs.getInt('reminder_minute') ?? 0;
      debugPrint(
          '✅ Found user-enabled bookkeeping reminder: ${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}');
      debugPrint('🔔 Re-configuring reminder task...');

      try {
        final notificationUtil = NotificationFactory.getInstance();
        // During cold start, asynchronous loading of languageProvider may not be complete; read the same preference key directly
        // (shared constant with the provider) so the in-app language override takes effect on the recovery path as well.
        final languageCode = prefs.getString(LanguageNotifier.languagePrefKey);
        final countryCode =
            prefs.getString(LanguageNotifier.languagePrefCountryKey);
        final l10n = resolveAppLocalizations(
            languageCode == null ? null : Locale(languageCode, countryCode));
        await notificationUtil.scheduleDailyReminder(
          id: 1001,
          title: l10n.reminderTitle,
          body: l10n.reminderDailyBody,
          hour: hour,
          minute: minute,
        );
        debugPrint('✅ Bookkeeping reminder successfully restored');
      } catch (e) {
        debugPrint('❌ Bookkeeping reminder setup failed (may be running on an unsupported platform): $e');
      }
    } else {
      debugPrint('ℹ️  User has not enabled bookkeeping reminders, skipping restoration');
    }
  } catch (e) {
    debugPrint('❌ Failed to restore bookkeeping reminders: $e');
    // Do not throw exceptions to avoid affecting app startup
  }
}

/// Restore screenshot auto-recognition settings (Android only)
///
/// Problem scenarios:
/// - After app restart, the screenshot monitoring service is lost
/// - Needs to automatically restore user's previous settings
///
/// Solution:
/// - Check if the user has enabled screenshot monitoring when the app starts
/// - If enabled, restart the monitoring service
Future<void> _restoreScreenshotMonitor(ProviderContainer container) async {
  if (!Platform.isAndroid) return;

  try {
    debugPrint('📸 Checking and restoring screenshot auto-recognition...');
    final screenshotMonitor = ScreenshotMonitorService(container);
    final isEnabled = await screenshotMonitor.isEnabled();

    if (isEnabled) {
      debugPrint('✅ Found user-enabled screenshot auto-recognition');
      debugPrint('🔄 Restarting monitoring service...');
      await screenshotMonitor.enable();
      debugPrint('✅ Screenshot monitoring service successfully restored');
    } else {
      debugPrint('ℹ️  User has not enabled screenshot auto-recognition, skipping restoration');
    }
  } catch (e) {
    debugPrint('❌ Failed to restore screenshot monitoring: $e');
    // Do not throw exceptions to avoid affecting app startup
  }
}

/// Initialize application mode
///
/// Read mode from SharedPreferences at app startup and set it to appModeProvider
/// This ensures subsequent usage of repositoryProvider gets the correct mode
/// [container] Provider container
Future<void> _initializeAppMode(ProviderContainer container) async {
  try {
    debugPrint('⏳ Initializing app mode...');

    // Read mode directly from SharedPreferences
    final prefs = await SharedPreferences.getInstance();
    final modeStr = prefs.getString('app_mode');
    final mode = modeStr != null ? AppMode.fromString(modeStr) : AppMode.local;

    // Use switchMode method to set mode, ensuring repositoryProvider immediately gets the correct mode
    // switchMode will not write to SharedPreferences repeatedly since the value already exists
    await container.read(appModeProvider.notifier).switchMode(mode);

    debugPrint('✅ App mode initialized: ${mode.label}');
  } catch (e, stackTrace) {
    debugPrint('⚠️  App mode initialization failed: $e');
    logger.error('Main', 'App mode initialization failed', e, stackTrace);
  }
}

/// Setup image sharing handler (Android exclusive)
///
/// Initialize ImageShareHandlerService to receive images shared from gallery or other apps
/// Shared images will automatically trigger the bookkeeping workflow
void _setupImageShareHandler(ProviderContainer container) {
  try {
    logger.info('App', '🖼️  [Android] Initializing image sharing handler service...');

    // Initialize service (automatically sets up MethodChannel listener)
    ImageShareHandlerService(container);

    logger.info('App', '✅ [Android] Image sharing handler service started');
  } catch (e) {
    logger.error('App', '❌ [Android] Image sharing handler service initialization failed', e);
    // Do not throw exceptions to avoid affecting app startup
  }
}

/// Setup URL listener (for AppLink)
///
/// Listen to beetracker:// URL Scheme calls
/// Supported URL formats:
/// - beetracker://voice - Voice bookkeeping
/// - beetracker://image - Image bookkeeping (from gallery)
/// - beetracker://camera - Camera bookkeeping
/// - beetracker://ai-chat - AI Assistant
/// - beetracker://add?amount=100&type=expense - Automatic bookkeeping
/// - beetracker://auto-billing?text=... - Text automatic bookkeeping (legacy compatibility)
/// - beetracker://quick-billing - Quick bookkeeping (legacy compatibility)
void _setupUrlListener(ProviderContainer container) {
  try {
    logger.info('AppLink', 'Initializing URL listener...');

    final appLinks = AppLinks();
    final appLinkService = AppLinkService(container);

    // Set navigation callback
    appLinkService.onNavigate = (action, {params}) {
      logger.info('AppLink', 'Trigger navigation: $action');
      if (action == AppLinkAction.newTransaction && params != null) {
        container.read(pendingNewTransactionTypeProvider.notifier).state =
            params.type;
        container.read(pendingNewTransactionCategoryIdProvider.notifier).state =
            params.categoryId;
      }
      if (action == AppLinkAction.open && params != null) {
        container.read(pendingOpenPageProvider.notifier).state = params.page;
      }
      container.read(pendingAppLinkActionProvider.notifier).state = action;
    };

    // Use Navigator's OverlayState to pop toast directly — deep-link is processed
    // during cold start / any page, without a nearby BuildContext; globalNavigatorKey.currentContext cannot be used
    // (it is above Overlay, Overlay.of cannot find ancestor Overlay). Fall back to logging when overlay is not ready
    // (most deep-link users are geeks, visible in log center).
    void showAppLinkToast(String message, {BeeTone tone = BeeTone.neutral}) {
      final overlay = globalNavigatorKey.currentState?.overlay;
      if (overlay != null) {
        showBeeToastOnOverlay(overlay, message, tone: tone);
      } else {
        logger.warning('AppLink', 'Overlay not ready, falling back toast to log: $message');
      }
    }

    // Automatic bookkeeping success prompt ("Recorded xx amount")
    appLinkService.onShowToast =
        (message) => showAppLinkToast(message, tone: BeeTone.success);

    // During cold start, uriLinkStream might emit startup URLs immediately when the app is still
    // in Splash pre-loading and providers are not yet ready. Directly calling handleUrl here would cause
    // currentLedgerProvider to still be loading, resulting in a false-positive "no ledger" silent failure (issue #162). Therefore:
    // stash when not ready, and process uniformly once appInitState becomes ready
    // (Splash complete, ledger restored, navigator attached).
    final pendingUris = <Uri>[];

    bool isAppReady() =>
        container.read(appInitStateProvider) == AppInitState.ready;

    Future<void> dispatch(Uri uri) async {
      try {
        final result = await appLinkService.handleUrl(uri);
        // Failure/intercept (incomplete parameters, missing category, etc.) → toast prompt user. Specific reasons
        // are already logged as warning in _handleAddTransaction, pop another layer here.
        if (!result.success && result.message != null) {
          logger.warning('AppLink', 'URL handling unsuccessful: $uri -> ${result.message}');
          showAppLinkToast(result.message!, tone: BeeTone.warning);
        }
      } catch (e, st) {
        logger.error('AppLink', 'URL handling exception: $uri', e, st);
      }
    }

    void flushPendingUris() {
      if (pendingUris.isEmpty) return;
      final uris = List<Uri>.from(pendingUris);
      pendingUris.clear();
      logger.info('AppLink', 'App is ready, processing ${uris.length} stashed URLs');
      for (final uri in uris) {
        dispatch(uri);
      }
    }

    // Flush URLs stashed during cold start when app becomes ready
    container.listen<AppInitState>(appInitStateProvider, (prev, next) {
      if (next == AppInitState.ready) flushPendingUris();
    });

    // Listen to URLs (initial cold start links + subsequent links while app is in background all go here)
    appLinks.uriLinkStream.listen((uri) {
      logger.info('AppLink', 'Received URL: $uri');
      if (AppLinkService.parseAction(uri) == AppLinkAction.authCallback) {
        dispatch(uri);
        return;
      }
      if (isAppReady()) {
        dispatch(uri);
      } else {
        logger.info('AppLink', 'App not ready, stashing cold-start URL: $uri');
        pendingUris.add(uri);
      }
    }, onError: (err) {
      logger.error('AppLink', 'URL listener error', err);
    });

    // Handle cold-start OAuth/verification deep links if the OS recreated the app
    // while the external browser was open.
    unawaited(() async {
      try {
        final initial = await appLinks.getInitialLink();
        if (initial != null &&
            AppLinkService.parseAction(initial) == AppLinkAction.authCallback) {
          await dispatch(initial);
        }
      } catch (e) {
        logger.warning('AppLink', 'Initial auth link check skipped: $e');
      }
    }());

    // Note: Do not use getInitialLink/getLatestLink because they cache old links
    // Rely solely on uriLinkStream, which triggers immediately when the app launches via URL

    logger.info('AppLink', 'URL listener started');
  } catch (e) {
    logger.error('AppLink', 'URL listener initialization failed', e);
    // Do not throw exceptions to avoid affecting app startup
  }
}

class NoGlowScrollBehavior extends MaterialScrollBehavior {
  const NoGlowScrollBehavior();
  @override
  Widget buildOverscrollIndicator(
      BuildContext context, Widget child, ScrollableDetails details) {
    return child; // Remove the glow effect on Android to avoid a red flash at the top
  }
}

class MainApp extends ConsumerWidget {
  const MainApp({super.key});

  // Determine which page to show based on initialization state and welcome page state
  Widget _getHomePage(AppInitState initState, WidgetRef ref) {
    // Login must come first before onboarding or main app.
    final authMachine = ref.watch(authSessionMachineProvider);
    if (authMachine.phase == AuthPhase.signingOut) {
      return const SplashPage();
    }
    final authUser = ref.watch(currentAuthUserProvider);
    if (authUser.isLoading) return const SplashPage();
    if (authUser.valueOrNull == null) {
      return const LoginPage();
    }

    final profileAsync = ref.watch(authProfileBootstrapProvider);
    if (profileAsync.isLoading) return const SplashPage();
    final profile = profileAsync.valueOrNull;
    if (profile != null && profile.needsOnboarding) {
      return SignupOnboardingPage(
        key: ValueKey('onboarding_${profile.userId}_${profile.needsName ? 1 : 3}'),
        resumeForSignedInUser: true,
        initialStep: profile.needsName ? 1 : 3,
        initialName: profile.displayName,
        initialNeedsAvatar: profile.needsAvatar,
      );
    }

    // Resolve first-launch routing before starting a data snapshot. Otherwise
    // an empty pre-onboarding cache could survive until setup creates a ledger.
    if (ref.watch(welcomeCheckProvider).isLoading) return const SplashPage();
    // First check if the welcome page needs to be shown
    final shouldShowWelcome = ref.watch(shouldShowWelcomeProvider);
    if (shouldShowWelcome) {
      return const WelcomePage();
    }

    // After welcome page is completed, show corresponding page based on initialization state
    if (initState != AppInitState.ready) {
      return const AppStartupGate(child: SizedBox.shrink());
    }

    // Check if lock screen needs to be shown
    final isLocked = ref.watch(isAppLockedProvider);
    if (isLocked) {
      return const AppLockScreen();
    }

    return const HomeStartupGate(child: BeeApp());
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Single source of truth: whenever auth transitions between signed-out and
    // signed-in, update the auth state machine and return to the root route so
    // pushed auth screens never block Home.
    ref.listen<AsyncValue<dynamic>>(currentAuthUserProvider, (prev, next) {
      final wasAuthed = prev?.valueOrNull != null;
      final isAuthed = next.valueOrNull != null;
      final nextUser = next.valueOrNull;
      if (!next.isLoading) {
        final machine = ref.read(authSessionMachineProvider.notifier);
        if (nextUser != null) {
          machine.onAuthenticated(userId: nextUser.id, email: nextUser.email);
        } else {
          machine.completeSignedOut();
        }
      }
      if (wasAuthed != isAuthed && !next.isLoading) {
        if (!isAuthed) {
          ref.read(lastSyncedUserIdProvider.notifier).state = null;
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          globalNavigatorKey.currentState?.popUntil((route) => route.isFirst);
        });
      }
    });

    // First check if the welcome page needs to be shown
    ref.watch(welcomeCheckProvider);

    // Check app initialization state
    final initState = ref.watch(appInitStateProvider);
    final selectedLanguage = ref.watch(languageProvider);

    // AppStartupGate starts initialization after first-launch routing settles.

    // Recurring transaction generation is handled uniformly in appSplashInitProvider

    final primary = ref.watch(displaySkinPrimaryColorProvider);
    final platform = Theme.of(context).platform;
    final theme = BeeTheme.lightTheme(platform: platform, primary: primary);
    final darkTheme = BeeTheme.darkTheme(platform: platform, primary: primary);
    // Clamp system font scaling to prevent UI overflow on devices with 15%+ settings
    final media = MediaQuery.of(context);
    // init font scale persistence
    ref.watch(fontScaleInitProvider);
    final customScale = ref.watch(effectiveFontScaleProvider);
    final clamped = media.textScaler.clamp(
      minScaleFactor: 0.85,
      maxScaleFactor: 1.15,
    );
    final combinedScale = clamped.scale(customScale); // returns double
    final newScaler = TextScaler.linear(combinedScale);
    return MediaQuery(
      data: media.copyWith(textScaler: newScaler),
      child: MaterialApp(
        navigatorKey: globalNavigatorKey,
        onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
        scrollBehavior: const NoGlowScrollBehavior(),
        debugShowCheckedModeBanner: false,
        theme: applyBeeCardTheme(theme),
        darkTheme: applyBeeCardTheme(darkTheme),
        themeMode: ref.watch(themeModeProvider),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [
          Locale('en'),
        ],
        locale: selectedLanguage,
        builder: (context, child) {
          final showPrivacy = ref.watch(showPrivacyScreenProvider);
          return BeeSystemBars(
              child: Stack(
            children: [
              child ?? const SizedBox.shrink(),
              if (showPrivacy)
                Positioned.fill(
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
                    child: Container(
                      color: Colors.black.withValues(alpha: 0.3),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.lock_outline_rounded,
                        size: 64,
                        color: Colors.white.withValues(alpha: 0.7),
                      ),
                    ),
                  ),
                ),
            ],
          ));
        },
        // Explicitly name the root route for precise route logging and popUntil recognition
        home: _getHomePage(initState, ref),
        onGenerateRoute: (settings) {
          if (settings.name == Navigator.defaultRouteName ||
              settings.name == '/') {
            return MaterialPageRoute(
                builder: (_) => _getHomePage(initState, ref),
                settings: const RouteSettings(name: '/'));
          }
          return null;
        },
      ),
    );
  }
}

/// One-time disk orphan file cleanup — cleans up leftovers from historical versions:
///   - `attachments/*.jpg` + `attachment_thumbs/*.jpg`: Historical sync pull deleted transactions by
///     only clearing table rows without clearing disk, or attachments not fully cleaned up by user clients before certain versions
///   - `custom_icons/*.png`: Older deleteCategory only deleted category rows, leaving local icon files pointed to by customIconPath
///
/// SharedPreferences flag `orphan_file_gc_v1_done` ensures it runs only once. All failures are
/// swallowed via try/catch — this is nice-to-have and should not block app startup.
Future<void> _runOrphanFileGcOnce(ProviderContainer container) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    const flagKey = 'orphan_file_gc_v1_done';
    if (prefs.getBool(flagKey) == true) return;

    final db = container.read(databaseProvider);

    // Yield to the main thread, let critical path run first
    await Future.delayed(const Duration(seconds: 3));

    var attCleaned = 0;
    var thumbCleaned = 0;
    var iconCleaned = 0;

    // --- attachments / attachment_thumbs ---
    try {
      final appDir = await getApplicationDocumentsDirectory();
      final attDir = Directory('${appDir.path}/attachments');
      if (await attDir.exists()) {
        final usedNames = <String>{
          for (final row in await db.select(db.transactionAttachments).get())
            row.fileName,
        };
        await for (final entity in attDir.list()) {
          if (entity is! File) continue;
          final name = p.basename(entity.path);
          if (!usedNames.contains(name)) {
            try {
              await entity.delete();
              attCleaned++;
            } catch (e) {
              logger.warning('OrphanGC', 'unlink attachment failed $name: $e');
            }
          }
        }
      }

      final cacheDir = await getTemporaryDirectory();
      final thumbDir = Directory('${cacheDir.path}/attachment_thumbs');
      if (await thumbDir.exists()) {
        // Thumbnail naming convention: `<basename(fileName)>_thumb.jpg`
        final usedThumbNames = <String>{
          for (final row in await db.select(db.transactionAttachments).get())
            '${p.basenameWithoutExtension(row.fileName)}_thumb.jpg',
        };
        await for (final entity in thumbDir.list()) {
          if (entity is! File) continue;
          final name = p.basename(entity.path);
          if (!usedThumbNames.contains(name)) {
            try {
              await entity.delete();
              thumbCleaned++;
            } catch (_) {/* best effort */}
          }
        }
      }
    } catch (e, st) {
      logger.warning('OrphanGC', 'attachment scan failed: $e\n$st');
    }

    // --- custom_icons ---
    try {
      final appDir = await getApplicationDocumentsDirectory();
      final iconDir = Directory('${appDir.path}/custom_icons');
      if (await iconDir.exists()) {
        final usedIconNames = <String>{};
        final categoryRows = await (db.select(db.categories)
              ..where((c) => c.customIconPath.isNotNull()))
            .get();
        for (final row in categoryRows) {
          final cp = row.customIconPath;
          if (cp != null && cp.trim().isNotEmpty) {
            usedIconNames.add(p.basename(cp));
          }
        }
        await for (final entity in iconDir.list()) {
          if (entity is! File) continue;
          final name = p.basename(entity.path);
          if (!usedIconNames.contains(name)) {
            try {
              await entity.delete();
              iconCleaned++;
            } catch (e) {
              logger.warning('OrphanGC', 'unlink custom icon failed $name: $e');
            }
          }
        }
      }
    } catch (e, st) {
      logger.warning('OrphanGC', 'custom_icons scan failed: $e\n$st');
    }

    await prefs.setBool(flagKey, true);
    logger.info(
      'OrphanGC',
      'One-time cleanup completed attachments=$attCleaned thumbs=$thumbCleaned icons=$iconCleaned',
    );
  } catch (e, st) {
    // No exception should affect app startup. It will retry on next startup (since flag is not set).
    logger.warning('OrphanGC', 'One-time cleanup exception (will retry on next startup): $e\n$st');
  }
}

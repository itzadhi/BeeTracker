import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ai/providers/ai_provider_manager.dart';
import 'database_providers.dart';
import 'home_summary_providers.dart';
import 'recording_category_columns_provider.dart';
import 'recording_category_sort_provider.dart';
import 'theme_providers.dart';
import 'feature_highlight_providers.dart';
import 'currency_providers.dart';
import 'statistics_providers.dart';
import 'budget_providers.dart';
import 'font_scale_provider.dart';
import 'update_providers.dart';
import 'app_update_providers.dart';
import 'smart_billing_providers.dart';
import '../data/db.dart';
import '../utils/month_range.dart';
import '../services/data/recurring_transaction_service.dart';
import '../services/billing/post_processor.dart';
import '../services/system/logger_service.dart';
import '../ai/providers/ai_constants.dart';
import '../services/platform/app_link_service.dart';
import 'security_providers.dart';
import 'sync_providers.dart';
import '../models/home_transaction_preview.dart';
import 'home_startup_preview_provider.dart';
export '../models/home_transaction_preview.dart' show TransactionDisplayItem;

// Bottom navigation index (0: Details, 1: Charts, 2: Ledgers, 3: Mine)
final bottomTabIndexProvider = StateProvider<int>((ref) => 0);

// AppLink pending action (used to notify UI layer to execute navigation)
final pendingAppLinkActionProvider =
    StateProvider<AppLinkAction?>((ref) => null);

// Manual entry pending type (expense/income, used with newTransaction action)
final pendingNewTransactionTypeProvider = StateProvider<String?>((ref) => null);

// Manual entry pending prefilled category id (used with newTransaction action, from widget
// "Quick Entry" deep link beetracker://new?type=...&category=<id>)
final pendingNewTransactionCategoryIdProvider =
    StateProvider<int?>((ref) => null);

// beetracker://open?page=... deep link pending target page (assets/budget/detail),
// used with AppLinkAction.open
final pendingOpenPageProvider = StateProvider<String?>((ref) => null);

// Home scroll-to-top trigger (triggers scroll every time value changes)
final homeScrollToTopProvider = StateProvider<int>((ref) => 0);

// Home switch-to-Stream mode trigger (triggered on user interaction)
final homeSwitchToStreamProvider = StateProvider<int>((ref) => 0);

// Currently selected month (first day), default to now
final selectedMonthProvider = StateProvider<DateTime>((ref) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, 1);
});

// View: 'month' or 'year'
final selectedViewProvider = StateProvider<String>((ref) => 'month');

// Check update status - prevent duplicate clicks
final checkUpdateLoadingProvider = StateProvider<bool>((ref) => false);

// Download progress status
final downloadProgressProvider = StateProvider<UpdateProgress?>((ref) => null);

// ---------- Analytics Hints Persistence (Local SharedPreferences) ----------
final analyticsHeaderHintDismissedProvider =
    FutureProvider.autoDispose<bool>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  final link = ref.keepAlive();
  ref.onDispose(() => link.close());
  return prefs.getBool('analytics_header_hint_dismissed') ?? false;
});

final analyticsChartHintDismissedProvider =
    FutureProvider.autoDispose<bool>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  final link = ref.keepAlive();
  ref.onDispose(() => link.close());
  return prefs.getBool('analytics_chart_hint_dismissed') ?? false;
});

class AnalyticsHintsSetter {
  Future<void> dismissHeader() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('analytics_header_hint_dismissed', true);
  }

  Future<void> dismissChart() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('analytics_chart_hint_dismissed', true);
  }
}

// ---------- FAB Long-press Tip Persistence ----------
final fabSpeedDialTipDismissedProvider =
    FutureProvider.autoDispose<bool>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  final link = ref.keepAlive();
  ref.onDispose(() => link.close());
  return prefs.getBool('fab_speed_dial_tip_dismissed') ?? false;
});

class FabSpeedDialTipSetter {
  Future<void> dismiss() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('fab_speed_dial_tip_dismissed', true);
  }
}

final fabSpeedDialTipSetterProvider = Provider<FabSpeedDialTipSetter>((ref) {
  return FabSpeedDialTipSetter();
});

final analyticsHintsSetterProvider = Provider<AnalyticsHintsSetter>((ref) {
  return AnalyticsHintsSetter();
});

// App initialization state
enum AppInitState {
  splash, // Show splash screen
  loading, // Initializing
  ready // Initialization complete, show main app
}

// App initialization state Provider
final appInitStateProvider =
    StateProvider<AppInitState>((ref) => AppInitState.splash);

// Search page amount range filter switch persistence
final searchAmountFilterEnabledProvider =
    FutureProvider.autoDispose<bool>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  final link = ref.keepAlive();
  ref.onDispose(() => link.close());
  return prefs.getBool('search_amount_filter_enabled') ?? false;
});

class SearchSettingsSetter {
  Future<void> setAmountFilterEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('search_amount_filter_enabled', enabled);
  }
}

final searchSettingsSetterProvider = Provider<SearchSettingsSetter>((ref) {
  return SearchSettingsSetter();
});

// Account feature enabled state persistence
final accountFeatureEnabledProvider =
    FutureProvider.autoDispose<bool>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  final link = ref.keepAlive();
  ref.onDispose(() => link.close());
  return prefs.getBool('account_feature_enabled') ?? true;
});

class AccountFeatureSetter {
  Future<void> setEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('account_feature_enabled', enabled);
  }
}

final accountFeatureSetterProvider = Provider<AccountFeatureSetter>((ref) {
  return AccountFeatureSetter();
});

// Legacy compatibility cache. The first Home receives the full, one-shot
// startup snapshot instead; later navigation always reads current data.
final cachedTransactionsProvider =
    StateProvider<List<TransactionDisplayItem>?>((ref) => null);

// Cached transaction data Provider (categories only, legacy compatible)
final cachedTransactionsWithCategoryProvider = StateProvider<
    List<
        ({
          Transaction t,
          Category? category,
          Account? account,
          Account? toAccount
        })>?>((ref) => null);

// App initialization Provider - Manage data preloading
final appSplashInitProvider = FutureProvider<void>((ref) async {
  const tag = 'Splash';
  logger.info(tag, 'Starting splash screen preloading');
  final startTime = DateTime.now();
  var stepTime = startTime;
  final handoff = ref.read(homeStartupPreviewHandoffProvider)..clear();
  var disposed = false;
  ref.onDispose(() => disposed = true);

  try {
    // Ensure base providers are initialized
    logger.info(tag, 'Initializing base configuration...');
    await Future.wait([
      ref.watch(primaryColorInitProvider.future),
      ref.watch(themeModeInitProvider.future),
      ref.watch(appInitProvider.future),
      ref.watch(fontScaleInitProvider.future),
      ref.watch(hideAmountsInitProvider.future),
      ref.watch(compactAmountInitProvider.future),
      ref.watch(homeSummaryPreferenceInitProvider.future),
      ref.read(recordingCategoryColumnsProvider.future),
      ref.read(recordingCategorySortProvider.future),
      ref.watch(skinAnimationInitProvider.future),
      ref.watch(skinCardMaterialInitProvider.future),
      ref.watch(featureHighlightInitProvider.future),
      ref.watch(showTransactionTimeInitProvider.future),
      ref.watch(noteDisplayModeInitProvider.future),
      ref.watch(noteHistoryPreferencesInitProvider.future),
      ref.watch(smartBillingAutoTagsInitProvider.future),
      ref.watch(smartBillingAutoAttachmentInitProvider.future),
      ref.watch(incomeExpenseColorSchemeInitProvider.future),
      ref.watch(displayNameInitProvider.future),
      ref.watch(baseCurrencyInitProvider.future),
      ref.watch(headerSkinInitProvider.future),
      ref.watch(securityInitProvider.future),
      // Upgrade reminders for APK distribution channels only restore local cache (no network), delivering results on the first frame of the home page.
      // Delay starting by one event: Riverpod does not allow modifying other providers during provider initialization.
      Future<void>(() => ref.read(appUpdateStateProvider.notifier).loadCached()),
    ]);
    logger.info(tag,
        'Base configuration initialization complete: ${DateTime.now().difference(stepTime).inMilliseconds}ms');
    stepTime = DateTime.now();

    if (disposed) return;

    // Finish startup writes before preparing the snapshot that Home will use.
    // Publishing the earlier rows would omit newly generated recurring bills.
    // Must wait for activeCloudConfigProvider parsing to complete first; otherwise, when BeeCount Cloud is active,
    // repositoryProvider might not have ChangeTracker mounted because configuration is still being read asynchronously,
    // causing generated periodic transactions to miss local_changes, and the first cloud sync to be fast-skipped, dropping orders.
    try {
      await ref.watch(activeCloudConfigProvider.future);
    } catch (e) {
      logger.warning(tag, 'Failed to read cloud service configuration, continuing local periodic scan: $e');
    }
    if (disposed) return;

    try {
      final generatedLedgerIds =
          await RecurringTransactionService.generatePendingTransactionsStatic(
        repository: ref.read(repositoryProvider),
        verbose: false,
      );
      if (disposed) return;
      for (final ledgerId in generatedLedgerIds) {
        await PostProcessor.runR(ref, ledgerId: ledgerId);
        if (disposed) return;
      }
      logger.info(tag,
          'Periodic transaction generation complete: ${DateTime.now().difference(stepTime).inMilliseconds}ms');
    } catch (e, stackTrace) {
      logger.error(tag, 'Periodic transaction generation failed', e, stackTrace);
    }

    if (disposed) return;
    // Configuration can replace the repository or selected ledger while an
    // async read is running. Only publish the final, still-current scope.
    while (true) {
      final repo = ref.read(repositoryProvider);

      // Preload key data for the current ledger
      final ledgerId = ref.read(currentLedgerIdProvider);
      final now = DateTime.now();
      // Month cycle label: when startDay > 1, today might belong to the "previous label month" (e.g., June 5 belongs to May cycle)
      final ledgerRow = await repo.getLedgerById(ledgerId);
      final startDay = (ledgerRow?.monthStartDay ?? 1).clamp(1, 28);
      final currentMonth = labelForDate(now, startDay);
      ref.read(selectedMonthProvider.notifier).state = currentMonth;

      // Parallel preloading: monthly totals + transaction list (timed separately)
      final monthlyParams = (ledgerId: ledgerId, month: currentMonth);
      ref.invalidate(monthlyTotalsProvider(monthlyParams));
      ref.invalidate(budgetOverviewProvider);

      // Wrap each task to record its duration
      Future<T> timed<T>(String name, Future<T> future) async {
        final start = DateTime.now();
        final result = await future;
        logger.info(
            tag, '$name: ${DateTime.now().difference(start).inMilliseconds}ms');
        return result;
      }

      // First-screen preload count limit (load only the first N items to speed up startup)
      const preloadLimit = 20;

      final results = await Future.wait([
        timed('Monthly Totals', ref.read(monthlyTotalsProvider(monthlyParams).future)),
        // Query only the first N items instead of all
        timed('Full First Screen (first $preloadLimit items)',
            handoff.prepare(repo, ledgerId, ref.read(databaseProvider))),
        // Preload budget overview to avoid home progress bar flashing
        timed('Budget Overview', ref.read(budgetOverviewProvider.future)),
        timed('Ledger Info', ref.read(currentLedgerProvider.future)),
      ]);

      final monthlyResult = results[0] as (double, double);
      final preview = results[1] as HomeTransactionPreview;
      if (disposed) return;
      if (!identical(repo, ref.read(repositoryProvider)) ||
          ledgerId != ref.read(currentLedgerIdProvider) ||
          !identical(handoff.peek(repo, ledgerId)?.preview, preview)) {
        continue;
      }

      ref.read(lastMonthlyTotalsProvider(monthlyParams).notifier).state =
          monthlyResult;
      ref.read(cachedTransactionsProvider.notifier).state = preview.rows;
      logger.info(tag,
          'Parallel preloading complete: ${DateTime.now().difference(stepTime).inMilliseconds}ms, full first screen ${preview.rows.length} items');
      stepTime = DateTime.now();

      // Ledger statistics asynchronous loading (does not block startup)
      Future.microtask(() async {
        if (disposed) return;
        final start = DateTime.now();
        await ref.read(countsForLedgerProvider(ledgerId).future);
        if (disposed) return;
        logger.info(tag,
            'Ledger Statistics (Async): ${DateTime.now().difference(start).inMilliseconds}ms');
      });

      break;
    }
  } catch (e, stackTrace) {
    if (disposed) return;
    handoff.clear();
    logger.error(tag, 'Failed to preload data', e, stackTrace);
    // Keep the startup boundary retryable. A failed read must not become a
    // "ready" Home with an empty list, a second spinner or stale cache.
    rethrow;
  }

  // Calculate data preload duration
  final dataLoadTime = DateTime.now().difference(startTime);
  logger.info(tag, 'Total preload duration: ${dataLoadTime.inMilliseconds}ms, switching to main app');
  if (!disposed) {
    ref.read(appInitStateProvider.notifier).state = AppInitState.ready;
  }
});

// Provider for whether the welcome page should be displayed
final shouldShowWelcomeProvider = StateProvider<bool>((ref) => false);

// Initialization check for whether the welcome page needs to be shown
final welcomeCheckProvider = FutureProvider<bool>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  final welcomeShown = prefs.getBool('welcome_shown') ?? false;
  if (!welcomeShown) {
    logger.info('Splash', 'First launch, showing welcome screen');
    ref.read(shouldShowWelcomeProvider.notifier).state = true;
    return true;
  }
  return false;
});

// Default income account ID persistence
final defaultIncomeAccountIdProvider =
    FutureProvider.autoDispose<int?>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  final link = ref.keepAlive();
  ref.onDispose(() => link.close());
  return prefs.getInt('default_income_account_id');
});

// Default expense account ID persistence
final defaultExpenseAccountIdProvider =
    FutureProvider.autoDispose<int?>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  final link = ref.keepAlive();
  ref.onDispose(() => link.close());
  return prefs.getInt('default_expense_account_id');
});

class DefaultAccountSetter {
  Future<void> setDefaultIncomeAccountId(int? accountId) async {
    final prefs = await SharedPreferences.getInstance();
    if (accountId == null) {
      await prefs.remove('default_income_account_id');
    } else {
      await prefs.setInt('default_income_account_id', accountId);
    }
  }

  Future<void> setDefaultExpenseAccountId(int? accountId) async {
    final prefs = await SharedPreferences.getInstance();
    if (accountId == null) {
      await prefs.remove('default_expense_account_id');
    } else {
      await prefs.setInt('default_expense_account_id', accountId);
    }
  }
}

final defaultAccountSetterProvider = Provider<DefaultAccountSetter>((ref) {
  return DefaultAccountSetter();
});

// AI assistant is disabled in BeeTracker for a faster, distraction-free UX.
final aiAssistantEnabledProvider =
    FutureProvider.autoDispose<bool>((ref) async => false);

class AIAssistantSetter {
  Future<void> setEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(AIConstants.keyAiBillExtractionEnabled, enabled);
    // Same as _saveToPrefs in ai_config_providers — allowing the "AI assistant switch"
    // change to be pushed to the server, so cross-device and web get the same value.
    try {
      AIProviderManager.onConfigChanged?.call();
    } catch (_) {}
  }
}

final aiAssistantSetterProvider = Provider<AIAssistantSetter>((ref) {
  return AIAssistantSetter();
});

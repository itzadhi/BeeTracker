import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/accounts/presentation/accounts_page.dart';
import '../features/analytics/presentation/analytics_page.dart';
import '../features/analytics/presentation/annual_report_page.dart';
import '../features/auth/domain/auth_state.dart';
import '../features/auth/presentation/auth_controller.dart';
import '../features/auth/presentation/login_page.dart';
import '../features/auth/presentation/onboarding_page.dart';
import '../features/auth/presentation/signup_page.dart';
import '../features/budgets/presentation/budgets_page.dart';
import '../features/calendar/presentation/calendar_page.dart';
import '../features/categories/presentation/categories_page.dart';
import '../features/home/presentation/home_page.dart';
import '../features/import_export/presentation/import_export_page.dart';
import '../features/ledgers/presentation/ledgers_page.dart';
import '../features/recurring/presentation/recurring_page.dart';
import '../features/settings/presentation/app_lock_page.dart';
import '../features/settings/presentation/data_management_page.dart';
import '../features/settings/presentation/log_center_page.dart';
import '../features/settings/presentation/privacy_policy_page.dart';
import '../features/settings/presentation/reminders_page.dart';
import '../features/settings/presentation/settings_page.dart';
import '../features/tags/presentation/tags_page.dart';
import '../features/transactions/presentation/search_page.dart';
import '../features/transactions/presentation/transaction_detail_page.dart';
import '../features/transactions/presentation/transaction_editor_page.dart';

final class _AuthRouterNotifier extends ChangeNotifier {
  _AuthRouterNotifier(this.ref) {
    ref.listen<AuthState>(authControllerProvider, (prev, next) {
      if (prev?.phase != next.phase ||
          prev?.userId != next.userId ||
          prev?.profile?.needsOnboarding != next.profile?.needsOnboarding) {
        notifyListeners();
      }
    });
  }

  final Ref ref;
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final notifier = _AuthRouterNotifier(ref);
  ref.onDispose(notifier.dispose);

  return GoRouter(
    initialLocation: '/login',
    refreshListenable: notifier,
    redirect: (context, state) {
      final auth = ref.read(authControllerProvider);
      final loc = state.matchedLocation;
      final isAuthRoute = loc == '/login' || loc == '/signup';

      if (!auth.isAuthenticated) {
        return isAuthRoute ? null : '/login';
      }

      final profile = auth.profile;
      if (profile != null && profile.needsOnboarding) {
        return loc == '/onboarding' ? null : '/onboarding';
      }

      if (isAuthRoute || loc == '/onboarding') {
        return '/home';
      }
      return null;
    },
    routes: [
      GoRoute(path: '/login', builder: (_, _) => const LoginPage()),
      GoRoute(path: '/signup', builder: (_, _) => const SignupPage()),
      GoRoute(
        path: '/onboarding',
        builder: (_, state) {
          final email = state.uri.queryParameters['email'];
          return OnboardingPage(initialEmail: email);
        },
      ),
      GoRoute(path: '/home', builder: (_, _) => const HomePage()),
      GoRoute(
        path: '/editor',
        builder: (_, state) {
          final type = state.uri.queryParameters['type'] ?? 'expense';
          final txId = state.uri.queryParameters['id'];
          return TransactionEditorPage(initialType: type, transactionId: txId);
        },
      ),
      GoRoute(path: '/search', builder: (_, _) => const SearchPage()),
      GoRoute(path: '/settings', builder: (_, _) => const SettingsPage()),
      GoRoute(path: '/accounts', builder: (_, _) => const AccountsPage()),
      GoRoute(path: '/categories', builder: (_, _) => const CategoriesPage()),
      GoRoute(path: '/tags', builder: (_, _) => const TagsPage()),
      GoRoute(path: '/calendar', builder: (_, _) => const CalendarPage()),
      GoRoute(path: '/app-lock', builder: (_, _) => const AppLockPage()),
      GoRoute(path: '/reminders', builder: (_, _) => const RemindersPage()),
      GoRoute(path: '/logs', builder: (_, _) => const LogCenterPage()),
      GoRoute(path: '/privacy', builder: (_, _) => const PrivacyPolicyPage()),
      GoRoute(
        path: '/data-management',
        builder: (_, _) => const DataManagementPage(),
      ),
      GoRoute(path: '/ledgers', builder: (_, _) => const LedgersPage()),
      GoRoute(path: '/budgets', builder: (_, _) => const BudgetsPage()),
      GoRoute(path: '/analytics', builder: (_, _) => const AnalyticsPage()),
      GoRoute(
        path: '/annual-report',
        builder: (_, _) => const AnnualReportPage(),
      ),
      GoRoute(
        path: '/bill-details',
        builder: (_, state) => TransactionDetailPage(
          transactionId: state.uri.queryParameters['id'] ?? '',
        ),
      ),
      GoRoute(path: '/recurring', builder: (_, _) => const RecurringPage()),
      GoRoute(
        path: '/import-export',
        builder: (_, _) => const ImportExportPage(),
      ),
    ],
  );
});

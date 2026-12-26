import 'package:beecount_ui/beecount_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../cloud/offline_sync_queue.dart';
import '../../../../data/db.dart' as db;
import '../../../../providers.dart';
import '../../../../providers/avatar_providers.dart';
import '../../../../providers/budget_providers.dart';
import '../../../../providers/cloud_heartbeat_provider.dart';
import '../../../../services/billing/post_processor.dart';
import '../../../../services/update/app_update_controller.dart';
import '../../../../theme.dart';
import '../../../../utils/transaction_edit_utils.dart';
import '../../../account/account_edit_page.dart';
import '../../../account/accounts_page.dart';
import '../../../budget/budget_edit_page.dart';
import '../../../budget/budget_page.dart';
import '../../../calendar/calendar_page.dart';
import '../../../cloud/cloud_sync_page.dart';
import '../../../report/annual_report_page.dart';
import '../../../report/statement_of_accounts_page.dart';
import '../../../settings/appearance_settings_page.dart';
import '../../../settings/automation_page.dart';
import '../../../settings/data_management_page.dart';
import '../../../settings/sync_choice_page.dart';
import '../../../transaction/search_page.dart';
import '../../../transaction/transaction_detail_page.dart';
import '../../../transaction/transaction_editor_page.dart';
import '../../analytics_page.dart';
import '../../ledgers_page_new.dart';
import '../../mine_page.dart';
import 'home_reference_parts.dart';

class HomeReferenceDashboard extends ConsumerStatefulWidget {
  const HomeReferenceDashboard({super.key});

  @override
  ConsumerState<HomeReferenceDashboard> createState() =>
      _HomeReferenceDashboardState();
}

class _HomeReferenceDashboardState
    extends ConsumerState<HomeReferenceDashboard> {
  int? _selectedAccountId;
  final _carouselCtrl = ScrollController();
  int _carouselPage = 0;
  int _txPageLimit = 25;
  Object? _balanceCacheKey;
  Future<double>? _balanceFuture;

  @override
  void initState() {
    super.initState();
    _carouselCtrl.addListener(_onCarouselScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppUpdateController.checkAfterFirstFrame(context);
    });
  }

  @override
  void dispose() {
    _carouselCtrl.removeListener(_onCarouselScroll);
    _carouselCtrl.dispose();
    super.dispose();
  }

  void _onCarouselScroll() {
    if (!_carouselCtrl.hasClients) return;
    final offset = _carouselCtrl.offset;
    final next = offset < 45
        ? 0
        : offset < 190
            ? 1
            : 2;
    if (next != _carouselPage) setState(() => _carouselPage = next);
  }

  void _push(Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  String _initialsFrom(String? email, String displayName) {
    final source =
        displayName.trim().isNotEmpty ? displayName.trim() : (email ?? 'BT');
    final parts = source.split(RegExp(r'[\s@._-]+')).where((e) => e.isNotEmpty);
    final list = parts.toList();
    if (list.length >= 2) {
      return '${list[0][0]}${list[1][0]}'.toUpperCase();
    }
    return source.substring(0, source.length >= 2 ? 2 : 1).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final ledgerId = ref.watch(currentLedgerIdProvider);
    final repo = ref.watch(repositoryProvider);
    final authUser = ref.watch(currentAuthUserProvider).valueOrNull;
    final avatarPath = ref.watch(avatarPathProvider).valueOrNull;
    final displayName = ref.watch(displayNameProvider);
    final accountsAsync = ref.watch(accountsStreamProvider(ledgerId));
    final budgetAsync = ref.watch(budgetOverviewProvider);
    final heartbeat = ref.watch(cloudHeartbeatProvider);

    final accounts = accountsAsync.valueOrNull ?? const <db.Account>[];
    final selectedAccount = _selectedAccountId == null
        ? null
        : accounts.where((a) => a.id == _selectedAccountId).firstOrNull;
    final selectedLabel = selectedAccount?.name ?? 'All account';

    final t = BeeTheme.tokensOf(context);
    return Container(
      color: t.bg,
      child: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 720;
            return StreamBuilder<
                List<
                    ({
                      db.Transaction t,
                      db.Category? category,
                      db.Account? account,
                      db.Account? toAccount
                    })>>(
              stream: repo.transactionsWithCategoryAll(ledgerId: ledgerId),
              builder: (context, txSnap) {
                final allRows = txSnap.data ?? const [];
                final filteredRows = _selectedAccountId == null
                    ? allRows
                    : allRows
                        .where((r) =>
                            r.t.accountId == _selectedAccountId ||
                            r.t.toAccountId == _selectedAccountId)
                        .toList();

                final now = DateTime.now();
                final startOfToday = DateTime(now.year, now.month, now.day);
                final startOfWeek =
                    startOfToday.subtract(Duration(days: now.weekday - 1));
                final startOfPrevWeek =
                    startOfWeek.subtract(const Duration(days: 7));

                double todayExp = 0;
                double weekExp = 0;
                double prevWeekExp = 0;
                for (final row in filteredRows) {
                  final t = row.t;
                  if (t.type != 'expense') continue;
                  final d = t.happenedAt.toLocal();
                  if (!d.isBefore(startOfToday)) {
                    todayExp += t.amount;
                  }
                  if (!d.isBefore(startOfWeek)) {
                    weekExp += t.amount;
                  } else if (!d.isBefore(startOfPrevWeek)) {
                    prevWeekExp += t.amount;
                  }
                }

                final weekDelta = prevWeekExp > 0
                    ? ((weekExp - prevWeekExp) / prevWeekExp) * 100
                    : 0.0;
                final dailyAvg = weekExp / now.weekday;
                final todayDelta = dailyAvg > 0
                    ? ((todayExp - dailyAvg) / dailyAvg) * 100
                    : 0.0;

                final balKey = (
                  ledgerId,
                  _selectedAccountId,
                  accounts.length,
                  filteredRows.length,
                  filteredRows.fold<double>(
                      0.0,
                      (acc, r) =>
                          acc +
                          (r.t.type == 'expense' ? -r.t.amount : r.t.amount)),
                );
                if (_balanceCacheKey != balKey || _balanceFuture == null) {
                  _balanceCacheKey = balKey;
                  _balanceFuture = _computeBalance(repo, ledgerId, accounts);
                }

                return FutureBuilder<double>(
                  future: _balanceFuture,
                  builder: (context, balSnap) {
                    final totalBalance = balSnap.data ?? 0.0;
                    final balDelta = totalBalance != 0 && weekExp > 0
                        ? ((totalBalance / (totalBalance + weekExp)) - 1) * -100
                        : 0.0;

                    final budgetTotal = budgetAsync.valueOrNull?.totalBudget;
                    final budgetPct = budgetTotal?.rate ?? 0.0;
                    final daysLeft = budgetAsync.valueOrNull?.daysRemaining ?? 0;

                    return CustomScrollView(
                      slivers: [
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                          sliver: SliverToBoxAdapter(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                RefHeader(
                                  avatarPath: avatarPath,
                                  initials: _initialsFrom(
                                      authUser?.email, displayName),
                                  onAvatarTap: () => _push(const MinePage()),
                                  onBellTap: () =>
                                      _push(const AutomationPage()),
                                  onMenuTap: _openNavMenu,
                                ),
                                const SizedBox(height: 16),
                                if (ref.watch(syncErrorProvider) != null) ...[
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 10),
                                    decoration: BoxDecoration(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .error
                                          .withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.cloud_off_rounded,
                                          size: 18,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .error,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            ref.watch(syncErrorProvider)!,
                                            style: TextStyle(
                                              color: t.textPrimary,
                                              fontSize: 12.5,
                                            ),
                                          ),
                                        ),
                                        TextButton(
                                          onPressed: () {
                                            final sync = ref
                                                .read(syncServiceProvider);
                                            OfflineSyncQueue.flush(
                                              uploadFn: (id) =>
                                                  sync.uploadCurrentLedger(
                                                      ledgerId: id),
                                              onCountChanged: (c) => ref
                                                  .read(pendingSyncCountProvider
                                                      .notifier)
                                                  .state = c,
                                              onErrorChanged: (e) => ref
                                                  .read(syncErrorProvider
                                                      .notifier)
                                                  .state = e,
                                            );
                                          },
                                          child: const Text('Retry'),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                ],
                                if (isWide)
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        flex: 5,
                                        child: Column(
                                          children: [
                                            RefSummaryCard(
                                              totalBalance: totalBalance,
                                              balanceDeltaPct: balDelta,
                                              todayExpense: todayExp,
                                              todayDeltaPct: todayDelta,
                                              weeklyExpense: weekExp,
                                              weeklyDeltaPct: weekDelta,
                                              selectedAccountLabel:
                                                  selectedLabel,
                                              loading: !balSnap.hasData &&
                                                  accountsAsync.isLoading,
                                              onAccountTap: () =>
                                                  _openAccountFilter(accounts),
                                            ),
                                            const SizedBox(height: 14),
                                            RefActionRow(
                                              onExpense: () => _push(
                                                const TransactionEditorPage(
                                                    initialKind: 'expense'),
                                              ),
                                              onIncome: () => _push(
                                                const TransactionEditorPage(
                                                    initialKind: 'income'),
                                              ),
                                              onSearch: () =>
                                                  _push(const SearchPage()),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 16),
                                      Expanded(
                                        flex: 4,
                                        child: Wrap(
                                          spacing: 12,
                                          runSpacing: 12,
                                          children: [
                                            DashedPlusCard(
                                                onTap: _openQuickCreate),
                                            CloudSyncHeartbeatCard(
                                              heartbeat: heartbeat,
                                              onTap: () =>
                                                  _push(const CloudSyncPage()),
                                            ),
                                            BudgetProgressCard(
                                              percent: budgetPct,
                                              title: budgetTotal != null
                                                  ? 'Monthly Budget'
                                                  : 'No Budget Set',
                                              subtitle: budgetTotal != null
                                                  ? '$daysLeft days left · ${DateFormat('MMM yyyy').format(now)}'
                                                  : 'Tap to configure',
                                              onTap: () =>
                                                  _push(const BudgetPage()),
                                              onMoreTap: () =>
                                                  _push(const BudgetEditPage()),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  )
                                else ...[
                                  RefSummaryCard(
                                    totalBalance: totalBalance,
                                    balanceDeltaPct: balDelta,
                                    todayExpense: todayExp,
                                    todayDeltaPct: todayDelta,
                                    weeklyExpense: weekExp,
                                    weeklyDeltaPct: weekDelta,
                                    selectedAccountLabel: selectedLabel,
                                    loading: !balSnap.hasData &&
                                        accountsAsync.isLoading,
                                    onAccountTap: () =>
                                        _openAccountFilter(accounts),
                                  ),
                                  const SizedBox(height: 14),
                                  RefActionRow(
                                    onExpense: () => _push(
                                      const TransactionEditorPage(
                                          initialKind: 'expense'),
                                    ),
                                    onIncome: () => _push(
                                      const TransactionEditorPage(
                                          initialKind: 'income'),
                                    ),
                                    onSearch: () => _push(const SearchPage()),
                                  ),
                                  const SizedBox(height: 14),
                                  SizedBox(
                                    height: 172,
                                    child: ListView(
                                      controller: _carouselCtrl,
                                      scrollDirection: Axis.horizontal,
                                      children: [
                                        DashedPlusCard(onTap: _openQuickCreate),
                                        const SizedBox(width: 10),
                                        CloudSyncHeartbeatCard(
                                          heartbeat: heartbeat,
                                          onTap: () =>
                                              _push(const CloudSyncPage()),
                                        ),
                                        const SizedBox(width: 10),
                                        BudgetProgressCard(
                                          percent: budgetPct,
                                          title: budgetTotal != null
                                              ? 'Monthly Budget'
                                              : 'No Budget Set',
                                          subtitle: budgetTotal != null
                                              ? '$daysLeft days left · ${DateFormat('MMM yyyy').format(now)}'
                                              : 'Tap to configure',
                                          onTap: () =>
                                              _push(const BudgetPage()),
                                          onMoreTap: () =>
                                              _push(const BudgetEditPage()),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  _CarouselDots(activeIndex: _carouselPage),
                                ],
                                const SizedBox(height: 18),
                                Text(
                                  'Recent Transactions',
                                  style: TextStyle(
                                    color: t.textPrimary,
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(height: 10),
                              ],
                            ),
                          ),
                        ),
                        if (txSnap.hasError)
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                children: [
                                  Text(
                                    'Could not load transactions.',
                                    style: TextStyle(color: t.textSecondary),
                                  ),
                                  const SizedBox(height: 8),
                                  TextButton(
                                    onPressed: () => setState(() {}),
                                    child: const Text('Retry'),
                                  ),
                                ],
                              ),
                            ),
                          )
                        else if (txSnap.connectionState ==
                                ConnectionState.waiting &&
                            allRows.isEmpty)
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.all(32),
                              child: Center(
                                child: CircularProgressIndicator(
                                    color: t.accent),
                              ),
                            ),
                          )
                        else if (filteredRows.isEmpty)
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 28),
                              child: Center(
                                child: Text(
                                  'No transactions yet. Tap Expense or Income to add one.',
                                  style: TextStyle(
                                    color: t.textSecondary,
                                    fontSize: 13.5,
                                  ),
                                ),
                              ),
                            ),
                          )
                        else
                          SliverPadding(
                            padding: EdgeInsets.fromLTRB(16, 0, 16,
                                MediaQuery.paddingOf(context).bottom + 24),
                            sliver: SliverList.separated(
                              itemCount: filteredRows.length > _txPageLimit
                                  ? _txPageLimit + 1
                                  : filteredRows.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 10),
                              itemBuilder: (context, i) {
                                if (i == _txPageLimit &&
                                    filteredRows.length > _txPageLimit) {
                                  return Center(
                                    child: TextButton(
                                      onPressed: () => setState(
                                          () => _txPageLimit += 25),
                                      child: Text(
                                        'Load more (${filteredRows.length - _txPageLimit} remaining)',
                                      ),
                                    ),
                                  );
                                }
                                final row = filteredRows[i];
                                return RefTransactionTile(
                                  tx: row.t,
                                  category: row.category,
                                  onTap: () => _push(
                                    TransactionDetailPage(
                                      transactionId: row.t.id,
                                      ledgerId: row.t.ledgerId,
                                    ),
                                  ),
                                  onEdit: () async {
                                    await TransactionEditUtils.editTransaction(
                                      context,
                                      ref,
                                      row.t,
                                      row.category,
                                    );
                                    if (mounted) {
                                      setState(() => _balanceCacheKey = null);
                                    }
                                  },
                                  onDelete: () => _deleteTransaction(row.t),
                                );
                              },
                            ),
                          ),
                      ],
                    );
                  },
                );
              },
            );
          },
        ),
      ),
    );
  }

  Future<void> _deleteTransaction(db.Transaction tx) async {
    final confirmed = await showBeeConfirm(
      context,
      title: 'Delete transaction',
      message: 'Delete this transaction? This cannot be undone.',
      confirmLabel: 'Delete',
      cancelLabel: 'Cancel',
      danger: true,
    );
    if (!confirmed || !mounted) return;
    try {
      await ref.read(repositoryProvider).deleteTransaction(tx.id);
      PostProcessor.sync(ref, ledgerId: tx.ledgerId);
      ref.invalidate(countsForLedgerProvider(tx.ledgerId));
      ref.read(statsRefreshProvider.notifier).state++;
      ref.read(budgetRefreshProvider.notifier).state++;
      updateAppWidget(ref);
      if (!mounted) return;
      setState(() => _balanceCacheKey = null);
      showBeeToast(context, 'Transaction deleted', tone: BeeTone.success);
    } catch (e) {
      if (!mounted) return;
      showBeeToast(context, 'Could not delete transaction',
          tone: BeeTone.error);
    }
  }

  Future<double> _computeBalance(
    dynamic repo,
    int ledgerId,
    List<db.Account> accounts,
  ) async {
    if (_selectedAccountId != null) {
      return await repo.getAccountBalance(_selectedAccountId!) as double;
    }
    if (accounts.isEmpty) {
      final stats = await repo.getLedgerStats(ledgerId: ledgerId);
      return (stats.totalIncome - stats.totalExpense) as double;
    }
    double sum = 0;
    for (final a in accounts) {
      if (!a.hidden) {
        sum += await repo.getAccountBalance(a.id) as double;
      }
    }
    return sum;
  }

  void _openAccountFilter(List<db.Account> accounts) {
    final t = BeeTheme.tokensOf(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: t.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            ListTile(
              title: Text('All account',
                  style: TextStyle(color: t.textPrimary)),
              trailing: _selectedAccountId == null
                  ? Icon(Icons.check, color: t.accent)
                  : null,
              onTap: () {
                setState(() => _selectedAccountId = null);
                Navigator.pop(ctx);
              },
            ),
            for (final a in accounts)
              ListTile(
                title: Text(a.name,
                    style: TextStyle(color: t.textPrimary)),
                trailing: _selectedAccountId == a.id
                    ? Icon(Icons.check, color: t.accent)
                    : null,
                onTap: () {
                  setState(() => _selectedAccountId = a.id);
                  Navigator.pop(ctx);
                },
              ),
            Divider(color: t.border),
            ListTile(
              leading: Icon(Icons.account_balance_wallet_outlined,
                  color: t.accent),
              title: Text('Manage Accounts',
                  style: TextStyle(color: t.textPrimary)),
              onTap: () {
                Navigator.pop(ctx);
                _push(const AccountsPage());
              },
            ),
          ],
        ),
      ),
    );
  }

  void _openQuickCreate() {
    final t = BeeTheme.tokensOf(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: t.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            ListTile(
              leading:
                  Icon(Icons.swap_horiz_rounded, color: t.textPrimary),
              title: Text('Transfer Between Accounts',
                  style: TextStyle(color: t.textPrimary)),
              onTap: () {
                Navigator.pop(ctx);
                _push(const TransactionEditorPage(initialKind: 'transfer'));
              },
            ),
            ListTile(
              leading:
                  Icon(Icons.pie_chart_outline_rounded, color: t.textPrimary),
              title: Text('Add / Edit Budget',
                  style: TextStyle(color: t.textPrimary)),
              onTap: () {
                Navigator.pop(ctx);
                _push(const BudgetEditPage());
              },
            ),
            ListTile(
              leading: Icon(Icons.account_balance_outlined,
                  color: t.textPrimary),
              title: Text('Add Account',
                  style: TextStyle(color: t.textPrimary)),
              onTap: () {
                Navigator.pop(ctx);
                _push(AccountEditPage(
                    ledgerId: ref.read(currentLedgerIdProvider)));
              },
            ),
          ],
        ),
      ),
    );
  }

  void _openNavMenu() {
    final t = BeeTheme.tokensOf(context);
    final items = <({IconData icon, String title, Widget page})>[
      (
        icon: Icons.insights_rounded,
        title: 'Insights & Analytics',
        page: const AnalyticsPage(showBack: true)
      ),
      (
        icon: Icons.account_balance_wallet_outlined,
        title: 'Accounts & Net Worth',
        page: const AccountsPage()
      ),
      (
        icon: Icons.pie_chart_outline_rounded,
        title: 'Budgets',
        page: const BudgetPage()
      ),
      (
        icon: Icons.swap_horiz_rounded,
        title: 'Transfer',
        page: const TransactionEditorPage(initialKind: 'transfer')
      ),
      (
        icon: Icons.calendar_month_outlined,
        title: 'Calendar',
        page: const CalendarPage()
      ),
      (
        icon: Icons.bar_chart_rounded,
        title: 'Annual Report',
        page: const AnnualReportPage()
      ),
      (
        icon: Icons.picture_as_pdf_outlined,
        title: 'Statement of Accounts',
        page: const StatementOfAccountsPage()
      ),
      (
        icon: Icons.book_outlined,
        title: 'Ledgers',
        page: const LedgersPageNew()
      ),
      (
        icon: Icons.cloud_done_outlined,
        title: 'Cloud Sync',
        page: const CloudSyncPage()
      ),
      (
        icon: Icons.tune_rounded,
        title: 'Sync Preferences',
        page: const SyncChoicePage()
      ),
      (
        icon: Icons.notifications_none_rounded,
        title: 'Reminders & Recurring',
        page: const AutomationPage()
      ),
      (
        icon: Icons.import_export_rounded,
        title: 'Import & Export Data',
        page: const DataManagementPage()
      ),
      (
        icon: Icons.settings_outlined,
        title: 'Settings',
        page: const AppearanceSettingsPage()
      ),
      (
        icon: Icons.person_outline_rounded,
        title: 'Profile & Account',
        page: const MinePage()
      ),
    ];

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: t.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.7,
          maxChildSize: 0.9,
          minChildSize: 0.4,
          builder: (_, scroll) => ListView.builder(
            controller: scroll,
            padding: const EdgeInsets.symmetric(vertical: 12),
            itemCount: items.length,
            itemBuilder: (_, i) {
              final item = items[i];
              return ListTile(
                leading: Icon(item.icon, color: t.textPrimary),
                title: Text(
                  item.title,
                  style: TextStyle(color: t.textPrimary, fontSize: 15),
                ),
                trailing: Icon(Icons.chevron_right_rounded,
                    color: t.textSecondary),
                onTap: () {
                  Navigator.pop(ctx);
                  _push(item.page);
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

class _CarouselDots extends StatelessWidget {
  const _CarouselDots({required this.activeIndex});
  final int activeIndex;

  @override
  Widget build(BuildContext context) {
    final t = BeeTheme.tokensOf(context);
    return Row(
      children: [
        for (int i = 0; i < 3; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            margin: const EdgeInsets.only(right: 6),
            width: i == activeIndex ? 16 : 5,
            height: 4,
            decoration: BoxDecoration(
              color: i == activeIndex
                  ? t.textPrimary
                  : t.textSecondary.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
      ],
    );
  }
}

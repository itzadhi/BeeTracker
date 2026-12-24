import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/inr_format.dart';
import '../../../shared/widgets/bee_pulse_loader.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../sync/domain/sync_state.dart';
import '../../transactions/domain/models.dart';
import '../../transactions/presentation/finance_providers.dart';

class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.beeColors;
    final profile = ref.watch(authControllerProvider.select((s) => s.profile));
    final syncState = ref.watch(syncStateProvider);
    final summaryAsync = ref.watch(homeSummaryProvider);
    final ledgersAsync = ref.watch(ledgersProvider);
    final selectedLedgerId = ref.watch(selectedLedgerIdProvider);
    final budgetsAsync = ref.watch(budgetsProvider);

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            await ref.read(authControllerProvider.notifier).runSync();
            ref.invalidate(homeSummaryProvider);
            ref.invalidate(ledgersProvider);
            ref.invalidate(budgetsProvider);
          },
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppTokens.pagePadding,
                  vertical: 12,
                ),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _HomeHeader(
                        initials: profile?.initials ?? 'B',
                        onAvatarTap: () => context.push('/settings'),
                        onAlertsTap: () => context.push('/recurring'),
                        onMenuTap: () => _openMenuSheet(context),
                      ),
                      if (syncState.status == SyncStatus.error ||
                          syncState.status == SyncStatus.offline) ...[
                        const SizedBox(height: 12),
                        _ErrorCard(
                          message:
                              syncState.errorMessage ??
                              'Cloud sync needs attention.',
                          onRetry: () => ref
                              .read(authControllerProvider.notifier)
                              .runSync(),
                        ),
                      ],
                      const SizedBox(height: 16),
                      summaryAsync.when(
                        data: (summary) => _SummaryCard(
                          summary: summary,
                          ledgers: ledgersAsync.value ?? const [],
                          selectedLedgerId: selectedLedgerId,
                          onSelectLedger: (id) => ref
                              .read(selectedLedgerIdProvider.notifier)
                              .select(id),
                        ),
                        loading: () => const _SummarySkeleton(),
                        error: (err, _) => _ErrorCard(
                          message: 'Could not load summary ($err)',
                          onRetry: () => ref.invalidate(homeSummaryProvider),
                        ),
                      ),
                      const SizedBox(height: 16),
                      _ActionRow(
                        onExpense: () => context.push('/editor?type=expense'),
                        onIncome: () => context.push('/editor?type=income'),
                        onSearch: () => context.push('/search'),
                      ),
                      const SizedBox(height: 16),
                      _CarouselSection(
                        syncState: syncState,
                        monthlyExpense: summaryAsync.value?.monthlyExpense ?? 0,
                        budgets: budgetsAsync.value ?? const [],
                        onAddTap: () => context.push('/editor?type=expense'),
                        onSyncTap: () =>
                            ref.read(authControllerProvider.notifier).runSync(),
                        onBudgetsTap: () => context.push('/budgets'),
                      ),
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Recent Transactions',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w500,
                                color: colors.textSecondary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          TextButton(
                            onPressed: () => context.push('/analytics'),
                            child: Text(
                              'Analytics',
                              style: TextStyle(color: colors.accentGreen),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
              ),
              summaryAsync.when(
                data: (summary) {
                  if (summary.recentTransactions.isEmpty) {
                    return SliverPadding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppTokens.pagePadding,
                      ),
                      sliver: SliverToBoxAdapter(
                        child: Container(
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            color: colors.card,
                            borderRadius: BorderRadius.circular(
                              AppTokens.radiusMd,
                            ),
                          ),
                          child: Text(
                            'No transactions yet. Tap Expense or Income to add one.',
                            style: TextStyle(color: colors.textSecondary),
                          ),
                        ),
                      ),
                    );
                  }

                  return SliverPadding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppTokens.pagePadding,
                    ),
                    sliver: SliverFixedExtentList.builder(
                      itemCount: summary.recentTransactions.length,
                      itemExtent: 82,
                      itemBuilder: (context, index) {
                        final tx = summary.recentTransactions[index];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _TransactionTile(
                            tx: tx,
                            onTap: () =>
                                context.push('/bill-details?id=${tx.id}'),
                          ),
                        );
                      },
                    ),
                  );
                },
                loading: () => const SliverToBoxAdapter(
                  child: Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: BeePulseLoader(label: 'Loading transactions...'),
                    ),
                  ),
                ),
                error: (_, _) =>
                    const SliverToBoxAdapter(child: SizedBox.shrink()),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          ),
        ),
      ),
    );
  }

  void _openMenuSheet(BuildContext context) {
    final colors = context.beeColors;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: colors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _MenuItem(
                  icon: Icons.book_outlined,
                  label: 'Ledgers',
                  onTap: () {
                    Navigator.pop(ctx);
                    context.push('/ledgers');
                  },
                ),
                _MenuItem(
                  icon: Icons.account_balance_wallet_outlined,
                  label: 'Accounts & Net Worth',
                  onTap: () {
                    Navigator.pop(ctx);
                    context.push('/accounts');
                  },
                ),
                _MenuItem(
                  icon: Icons.calendar_month_outlined,
                  label: 'Calendar',
                  onTap: () {
                    Navigator.pop(ctx);
                    context.push('/calendar');
                  },
                ),
                _MenuItem(
                  icon: Icons.pie_chart_outline,
                  label: 'Analytics & Reports',
                  onTap: () {
                    Navigator.pop(ctx);
                    context.push('/analytics');
                  },
                ),
                _MenuItem(
                  icon: Icons.auto_stories_outlined,
                  label: 'Annual Report',
                  onTap: () {
                    Navigator.pop(ctx);
                    context.push('/annual-report');
                  },
                ),
                _MenuItem(
                  icon: Icons.donut_large_outlined,
                  label: 'Budgets',
                  onTap: () {
                    Navigator.pop(ctx);
                    context.push('/budgets');
                  },
                ),
                _MenuItem(
                  icon: Icons.repeat_rounded,
                  label: 'Recurring Bills',
                  onTap: () {
                    Navigator.pop(ctx);
                    context.push('/recurring');
                  },
                ),
                _MenuItem(
                  icon: Icons.storage_outlined,
                  label: 'Data Management',
                  onTap: () {
                    Navigator.pop(ctx);
                    context.push('/data-management');
                  },
                ),
                _MenuItem(
                  icon: Icons.settings_outlined,
                  label: 'Settings',
                  onTap: () {
                    Navigator.pop(ctx);
                    context.push('/settings');
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _HomeHeader extends StatelessWidget {
  const _HomeHeader({
    required this.initials,
    required this.onAvatarTap,
    required this.onAlertsTap,
    required this.onMenuTap,
  });

  final String initials;
  final VoidCallback onAvatarTap;
  final VoidCallback onAlertsTap;
  final VoidCallback onMenuTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    return Row(
      children: [
        InkWell(
          onTap: onAvatarTap,
          borderRadius: BorderRadius.circular(20),
          child: CircleAvatar(
            radius: 20,
            backgroundColor: colors.raised,
            child: Text(
              initials,
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        const Spacer(),
        _CircleIconBtn(
          icon: Icons.notifications_none_rounded,
          tooltip: 'Reminders',
          onTap: onAlertsTap,
        ),
        const SizedBox(width: 10),
        _CircleIconBtn(
          icon: Icons.drag_handle_rounded,
          tooltip: 'Menu',
          onTap: onMenuTap,
        ),
      ],
    );
  }
}

class _CircleIconBtn extends StatelessWidget {
  const _CircleIconBtn({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: colors.card, shape: BoxShape.circle),
          child: Icon(icon, size: 20, color: colors.textPrimary),
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.summary,
    required this.ledgers,
    required this.selectedLedgerId,
    required this.onSelectLedger,
  });

  final HomeSummary summary;
  final List<LedgerModel> ledgers;
  final String? selectedLedgerId;
  final ValueChanged<String?> onSelectLedger;

  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    final activeLedgerName = selectedLedgerId == null
        ? 'All account'
        : ledgers
                  .where((l) => l.id == selectedLedgerId)
                  .map((l) => l.name)
                  .firstOrNull ??
              'All account';

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Total Balance',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.textSecondary, fontSize: 13),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: PopupMenuButton<String?>(
                  onSelected: onSelectLedger,
                  color: colors.raised,
                  itemBuilder: (_) => [
                    const PopupMenuItem<String?>(
                      value: null,
                      child: Text('All account'),
                    ),
                    ...ledgers.map(
                      (l) => PopupMenuItem<String?>(
                        value: l.id,
                        child: Text(l.name),
                      ),
                    ),
                  ],
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          activeLedgerName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: colors.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            InrFormat.format(summary.totalBalance),
            style: TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.w600,
              color: colors.textPrimary,
              letterSpacing: -0.6,
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: colors.raised,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "Today's Expense",
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        InrFormat.formatExpense(summary.todayExpense),
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Weekly Expense',
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        InrFormat.formatExpense(summary.weeklyExpense),
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SummarySkeleton extends StatelessWidget {
  const _SummarySkeleton();

  @override
  Widget build(BuildContext context) {
    return const BeeSkeletonBox(height: 170, radius: AppTokens.radiusLg);
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(message, style: TextStyle(color: colors.danger)),
          ),
          TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.onExpense,
    required this.onIncome,
    required this.onSearch,
  });

  final VoidCallback onExpense;
  final VoidCallback onIncome;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    return Row(
      children: [
        Expanded(
          child: SizedBox(
            height: 42,
            child: ElevatedButton.icon(
              onPressed: onExpense,
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.textPrimary,
                foregroundColor: colors.background,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                ),
              ),
              icon: const Icon(Icons.north_east_rounded, size: 18),
              label: const Text('Expense'),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: SizedBox(
            height: 42,
            child: ElevatedButton.icon(
              onPressed: onIncome,
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.card,
                foregroundColor: colors.textPrimary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                ),
              ),
              icon: const Icon(Icons.south_west_rounded, size: 18),
              label: const Text('Income'),
            ),
          ),
        ),
        const SizedBox(width: 8),
        _CircleIconBtn(
          icon: Icons.search_rounded,
          tooltip: 'Search',
          onTap: onSearch,
        ),
      ],
    );
  }
}

class _CarouselSection extends StatelessWidget {
  const _CarouselSection({
    required this.syncState,
    required this.monthlyExpense,
    required this.budgets,
    required this.onAddTap,
    required this.onSyncTap,
    required this.onBudgetsTap,
  });

  final SyncState syncState;
  final double monthlyExpense;
  final List<BudgetModel> budgets;
  final VoidCallback onAddTap;
  final VoidCallback onSyncTap;
  final VoidCallback onBudgetsTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    final budgetTotal = budgets.fold<double>(0, (sum, b) => sum + b.amount);
    final budgetRatio = budgetTotal <= 0
        ? 0.0
        : (monthlyExpense / budgetTotal).clamp(0.0, 1.0);
    final budgetPct = (budgetRatio * 100).round();

    final heartbeatColor = switch (syncState.status) {
      SyncStatus.error => colors.danger,
      SyncStatus.syncing => colors.warning,
      _ =>
        syncState.heartbeatOnline ? colors.accentGreen : colors.textSecondary,
    };

    return SizedBox(
      height: 164,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          InkWell(
            onTap: onAddTap,
            borderRadius: BorderRadius.circular(AppTokens.radiusMd),
            child: Container(
              width: 56,
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                border: Border.all(color: colors.border),
              ),
              child: Icon(Icons.add_rounded, color: colors.textSecondary),
            ),
          ),
          const SizedBox(width: 10),
          InkWell(
            onTap: onSyncTap,
            borderRadius: BorderRadius.circular(AppTokens.radiusMd),
            child: Container(
              width: 160,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Cloud Sync',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: heartbeatColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    syncState.errorMessage ??
                        switch (syncState.status) {
                          SyncStatus.syncing => 'Syncing your records...',
                          SyncStatus.synced =>
                            syncState.heartbeatLatencyMs != null
                                ? 'Synced · ${syncState.heartbeatLatencyMs} ms'
                                : 'All changes synced',
                          SyncStatus.offline => 'Offline · Saved locally',
                          SyncStatus.error => 'Sync failed · Tap to retry',
                          SyncStatus.idle => 'Tap to sync now',
                        },
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: colors.textSecondary, fontSize: 12),
                  ),
                  const Spacer(),
                  Row(
                    children: [
                      Text(
                        syncState.status == SyncStatus.error ||
                                syncState.status == SyncStatus.offline
                            ? 'Retry '
                            : 'Sync ',
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        'Now',
                        style: TextStyle(
                          color: syncState.status == SyncStatus.error
                              ? colors.danger
                              : colors.accentGreen,
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                      ),
                      const Spacer(),
                      Icon(
                        Icons.arrow_forward_rounded,
                        size: 16,
                        color: colors.textPrimary,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          InkWell(
            onTap: onBudgetsTap,
            borderRadius: BorderRadius.circular(AppTokens.radiusMd),
            child: Container(
              width: 146,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Budgets',
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                  const Spacer(),
                  Center(
                    child: SizedBox(
                      width: 58,
                      height: 58,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          CircularProgressIndicator(
                            value: budgetRatio,
                            strokeWidth: 5,
                            backgroundColor: colors.raised,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              colors.textPrimary,
                            ),
                          ),
                          Text(
                            '$budgetPct%',
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    budgetTotal > 0
                        ? InrFormat.compact(budgetTotal)
                        : 'Set a budget',
                    style: TextStyle(color: colors.textSecondary, fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TransactionTile extends StatelessWidget {
  const _TransactionTile({required this.tx, required this.onTap});

  final TransactionModel tx;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    final isExpense = tx.type == TxType.expense;
    final title = tx.note?.isNotEmpty == true
        ? tx.note!
        : (tx.categoryName ?? tx.type.name.toUpperCase());
    final dateStr = DateFormat('d MMM · hh:mm a').format(tx.occurredAt);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: colors.raised,
                shape: BoxShape.circle,
              ),
              child: Icon(
                isExpense
                    ? Icons.arrow_upward_rounded
                    : Icons.arrow_downward_rounded,
                size: 18,
                color: isExpense ? colors.textPrimary : colors.accentGreen,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w500,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    dateStr,
                    style: TextStyle(color: colors.textSecondary, fontSize: 12),
                  ),
                ],
              ),
            ),
            Text(
              isExpense
                  ? InrFormat.formatExpense(tx.amount)
                  : InrFormat.format(tx.amount, showSign: true),
              style: TextStyle(
                color: isExpense ? colors.textPrimary : colors.accentGreen,
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuItem extends StatelessWidget {
  const _MenuItem({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    return ListTile(
      leading: Icon(icon, color: colors.textPrimary),
      title: Text(label, style: TextStyle(color: colors.textPrimary)),
      onTap: onTap,
    );
  }
}

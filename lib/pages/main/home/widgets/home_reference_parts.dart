import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../data/db.dart' as db;
import '../../../../providers/cloud_heartbeat_provider.dart';
import '../../../../theme.dart';

String formatInr(double value, {bool compact = false}) {
  final absVal = value.abs();
  final fmt = NumberFormat('#,##0', 'en_IN');
  return fmt.format(absVal.round());
}

class RefHeader extends StatelessWidget {
  const RefHeader({
    super.key,
    required this.avatarPath,
    required this.initials,
    required this.onAvatarTap,
    required this.onBellTap,
    required this.onMenuTap,
  });

  final String? avatarPath;
  final String initials;
  final VoidCallback onAvatarTap;
  final VoidCallback onBellTap;
  final VoidCallback onMenuTap;

  @override
  Widget build(BuildContext context) {
    final t = BeeTheme.tokensOf(context);
    final hasFile = avatarPath != null &&
        avatarPath!.isNotEmpty &&
        File(avatarPath!).existsSync();

    return Row(
      children: [
        GestureDetector(
          onTap: onAvatarTap,
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: t.raised,
              image: hasFile
                  ? DecorationImage(
                      image: FileImage(File(avatarPath!)),
                      fit: BoxFit.cover,
                    )
                  : null,
            ),
            alignment: Alignment.center,
            child: hasFile
                ? null
                : Text(
                    initials,
                    style: TextStyle(
                      color: t.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
          ),
        ),
        const Spacer(),
        _CircleIconBtn(
          onTap: onBellTap,
          child: Icon(
            Icons.notifications_none_rounded,
            color: t.textPrimary,
            size: 20,
          ),
        ),
        const SizedBox(width: 10),
        _CircleIconBtn(
          onTap: onMenuTap,
          child: const _TwoLineMenuIcon(),
        ),
      ],
    );
  }
}

class _CircleIconBtn extends StatelessWidget {
  const _CircleIconBtn({required this.onTap, required this.child});
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = BeeTheme.tokensOf(context);
    return Material(
      color: t.raised,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(width: 40, height: 40, child: Center(child: child)),
      ),
    );
  }
}

class _TwoLineMenuIcon extends StatelessWidget {
  const _TwoLineMenuIcon();

  @override
  Widget build(BuildContext context) {
    final t = BeeTheme.tokensOf(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 16,
          height: 1.6,
          decoration: BoxDecoration(
            color: t.textPrimary,
            borderRadius: BorderRadius.circular(1),
          ),
        ),
        const SizedBox(height: 5),
        Container(
          width: 16,
          height: 1.6,
          decoration: BoxDecoration(
            color: t.textPrimary,
            borderRadius: BorderRadius.circular(1),
          ),
        ),
      ],
    );
  }
}

class RefSummaryCard extends StatelessWidget {
  const RefSummaryCard({
    super.key,
    required this.totalBalance,
    required this.balanceDeltaPct,
    required this.todayExpense,
    required this.todayDeltaPct,
    required this.weeklyExpense,
    required this.weeklyDeltaPct,
    required this.selectedAccountLabel,
    required this.onAccountTap,
    this.loading = false,
  });

  final double totalBalance;
  final double balanceDeltaPct;
  final double todayExpense;
  final double todayDeltaPct;
  final double weeklyExpense;
  final double weeklyDeltaPct;
  final String selectedAccountLabel;
  final VoidCallback onAccountTap;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final t = BeeTheme.tokensOf(context);
    final pctSign = balanceDeltaPct >= 0 ? '+' : '';
    return Container(
      constraints: const BoxConstraints(minHeight: 204),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: t.border),
      ),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                'Total Balance',
                style: TextStyle(
                  color: t.textSecondary,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w400,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: InkWell(
                    onTap: onAccountTap,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 4, vertical: 2),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              selectedAccountLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: t.textSecondary,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.keyboard_arrow_down_rounded,
                            color: t.textSecondary,
                            size: 16,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Flexible(
                child: loading
                    ? Container(
                        width: 150,
                        height: 36,
                        decoration: BoxDecoration(
                          color: t.raised,
                          borderRadius: BorderRadius.circular(8),
                        ),
                      )
                    : Text(
                        '${totalBalance < 0 ? '- ' : ''}₹ ${formatInr(totalBalance)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: t.textPrimary,
                          fontSize: 32,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.5,
                        ),
                      ),
              ),
              const SizedBox(width: 10),
              Container(
                margin: const EdgeInsets.only(top: 4),
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: t.positive.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '$pctSign${balanceDeltaPct.toStringAsFixed(1)}%',
                  style: TextStyle(
                    color: t.positive,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: t.raised,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _MiniStat(
                    label: "Today's Expense",
                    amount: todayExpense > 0
                        ? '- ₹ ${formatInr(todayExpense)}'
                        : '₹ 0',
                    deltaPct: todayDeltaPct,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _MiniStat(
                    label: 'Weekly Expense',
                    amount: weeklyExpense > 0
                        ? '- ₹ ${formatInr(weeklyExpense)}'
                        : '₹ 0',
                    deltaPct: weeklyDeltaPct,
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

class _MiniStat extends StatelessWidget {
  const _MiniStat({
    required this.label,
    required this.amount,
    required this.deltaPct,
  });

  final String label;
  final String amount;
  final double deltaPct;

  @override
  Widget build(BuildContext context) {
    final t = BeeTheme.tokensOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: t.textSecondary,
            fontSize: 11.5,
          ),
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            Flexible(
              child: Text(
                amount,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: t.textPrimary,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '▾ ${deltaPct.abs().toStringAsFixed(1)}%',
              style: TextStyle(
                color: t.positive,
                fontSize: 10.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class RefActionRow extends StatelessWidget {
  const RefActionRow({
    super.key,
    required this.onExpense,
    required this.onIncome,
    required this.onSearch,
  });

  final VoidCallback onExpense;
  final VoidCallback onIncome;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    final t = BeeTheme.tokensOf(context);
    return SizedBox(
      height: 42,
      child: Row(
        children: [
          Expanded(
            child: Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  width: 36,
                  height: 22,
                  color: t.neck,
                ),
                Row(
                  children: [
                    Expanded(
                      child: Material(
                        color: t.pillPrimaryBg,
                        borderRadius: BorderRadius.circular(22),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(22),
                          onTap: onExpense,
                          child: SizedBox(
                            height: 42,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.north_east_rounded,
                                    color: t.pillPrimaryFg, size: 17),
                                const SizedBox(width: 6),
                                Text(
                                  'Expense',
                                  style: TextStyle(
                                    color: t.pillPrimaryFg,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Material(
                        color: t.pillSecondaryBg,
                        borderRadius: BorderRadius.circular(22),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(22),
                          onTap: onIncome,
                          child: SizedBox(
                            height: 42,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.south_west_rounded,
                                    color: t.pillSecondaryFg, size: 17),
                                const SizedBox(width: 6),
                                Text(
                                  'Income',
                                  style: TextStyle(
                                    color: t.pillSecondaryFg,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          _CircleIconBtn(
            onTap: onSearch,
            child: Icon(
              Icons.search_rounded,
              color: t.textPrimary,
              size: 20,
            ),
          ),
        ],
      ),
    );
  }
}

class DashedPlusCard extends StatelessWidget {
  const DashedPlusCard({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = BeeTheme.tokensOf(context);
    return GestureDetector(
      onTap: onTap,
      child: CustomPaint(
        painter: _DashedRectPainter(color: t.border),
        child: SizedBox(
          width: 48,
          height: 172,
          child: Center(
            child: Icon(Icons.add_rounded, color: t.textPrimary, size: 22),
          ),
        ),
      ),
    );
  }
}

class _DashedRectPainter extends CustomPainter {
  _DashedRectPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(16),
    );
    final path = Path()..addRRect(rrect);
    const dash = 5.0;
    const gap = 5.0;
    for (final metric in path.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        final next = (distance + dash).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRectPainter oldDelegate) =>
      oldDelegate.color != color;
}

class CloudSyncHeartbeatCard extends StatefulWidget {
  const CloudSyncHeartbeatCard({
    super.key,
    required this.heartbeat,
    required this.onTap,
  });

  final CloudHeartbeatStatus heartbeat;
  final VoidCallback onTap;

  @override
  State<CloudSyncHeartbeatCard> createState() => _CloudSyncHeartbeatCardState();
}

class _CloudSyncHeartbeatCardState extends State<CloudSyncHeartbeatCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = BeeTheme.tokensOf(context);
    final scheme = Theme.of(context).colorScheme;
    final hb = widget.heartbeat;
    final dotColor = switch (hb.state) {
      HeartbeatState.healthy => t.positive,
      HeartbeatState.checking => t.accent,
      HeartbeatState.offline => scheme.error,
    };
    final statusDesc = switch (hb.state) {
      HeartbeatState.healthy =>
        'Live heartbeat active${hb.latencyMs != null ? ' · ${hb.latencyMs}ms' : ''} · Default cloud locked.',
      HeartbeatState.checking => 'Checking live cloud heartbeat...',
      HeartbeatState.offline => 'Cloud unreachable · Local SQLite active.',
    };

    return Material(
      color: t.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: t.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: widget.onTap,
        child: Container(
          width: 158,
          height: 172,
          padding: const EdgeInsets.all(14),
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
                        color: t.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  AnimatedBuilder(
                    animation: _pulse,
                    builder: (_, __) => Container(
                      width: 8,
                      height: 8,
                      margin: const EdgeInsets.only(right: 6),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: dotColor,
                        boxShadow: [
                          BoxShadow(
                            color: dotColor.withValues(
                                alpha: 0.35 + 0.4 * _pulse.value),
                            blurRadius: 6 + 4 * _pulse.value,
                            spreadRadius: 1,
                          ),
                        ],
                      ),
                    ),
                  ),
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: t.raised,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.cloud_done_outlined,
                        color: t.textPrimary, size: 13),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                statusDesc,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: t.textSecondary,
                  fontSize: 11.5,
                  height: 1.35,
                ),
              ),
              const Spacer(),
              Row(
                children: [
                  Expanded(
                    child: RichText(
                      text: TextSpan(
                        style: TextStyle(
                          color: t.textPrimary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          height: 1.2,
                        ),
                        children: [
                          const TextSpan(text: 'Open\n'),
                          const TextSpan(text: 'Cloud '),
                          TextSpan(
                            text: 'Sync',
                            style: TextStyle(
                              color: t.positive,
                              shadows: [
                                Shadow(
                                  color: t.positive.withValues(alpha: 0.65),
                                  blurRadius: 10,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Icon(Icons.arrow_forward_rounded,
                      color: t.textPrimary, size: 18),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class BudgetProgressCard extends StatelessWidget {
  const BudgetProgressCard({
    super.key,
    required this.percent,
    required this.title,
    required this.subtitle,
    required this.onTap,
    required this.onMoreTap,
  });

  final double percent;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final VoidCallback onMoreTap;

  @override
  Widget build(BuildContext context) {
    final t = BeeTheme.tokensOf(context);
    final pctClamped = percent.clamp(0.0, 1.0);
    final pctText = '${(pctClamped * 100).round()}%';

    return Material(
      color: t.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: t.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          width: 148,
          height: 172,
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              Row(
                children: [
                  Text(
                    'Budgets',
                    style: TextStyle(
                      color: t.textPrimary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const Spacer(),
                  GestureDetector(
                    onTap: onMoreTap,
                    child: Icon(Icons.more_horiz_rounded,
                        color: t.textSecondary, size: 18),
                  ),
                ],
              ),
              const Spacer(),
              SizedBox(
                width: 60,
                height: 60,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox(
                      width: 58,
                      height: 58,
                      child: CircularProgressIndicator(
                        value: pctClamped,
                        strokeWidth: 4.5,
                        backgroundColor: t.raised,
                        valueColor:
                            AlwaysStoppedAnimation<Color>(t.accent),
                        strokeCap: StrokeCap.round,
                      ),
                    ),
                    Text(
                      pctText,
                      style: TextStyle(
                        color: t.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: t.textPrimary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: t.textSecondary,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class RefTransactionTile extends StatelessWidget {
  const RefTransactionTile({
    super.key,
    required this.tx,
    required this.category,
    required this.onTap,
  });

  final db.Transaction tx;
  final db.Category? category;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = BeeTheme.tokensOf(context);
    final isIncome = tx.type == 'income';
    final isTransfer = tx.type == 'transfer';
    final title = (tx.note != null && tx.note!.trim().isNotEmpty)
        ? tx.note!.trim()
        : (category?.name ??
            (isIncome ? 'Income' : isTransfer ? 'Transfer' : 'Expense'));
    final dateStr =
        DateFormat('d MMMM · hh:mm a').format(tx.happenedAt.toLocal());
    final sign = isIncome ? '+ ' : (isTransfer ? '' : '- ');
    final amountColor = isIncome ? t.positive : t.textPrimary;

    return Material(
      color: t.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: t.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          height: 74,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: t.raised,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(
                  isIncome
                      ? Icons.south_west_rounded
                      : isTransfer
                          ? Icons.swap_horiz_rounded
                          : Icons.receipt_long_rounded,
                  color: isIncome ? t.positive : t.textPrimary,
                  size: 19,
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
                        color: t.textPrimary,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      dateStr,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: t.textSecondary,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                tx.amount > 0 ? '$sign₹ ${formatInr(tx.amount)}' : '₹ 0',
                style: TextStyle(
                  color: amountColor,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/inr_format.dart';
import '../../transactions/domain/models.dart';
import '../../transactions/presentation/finance_providers.dart';

class AnalyticsPage extends ConsumerWidget {
  const AnalyticsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.beeColors;
    final summaryAsync = ref.watch(homeSummaryProvider);

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(title: const Text('Analytics')),
      body: summaryAsync.when(
        data: (summary) {
          final byCat = <String, double>{};
          for (final tx in summary.recentTransactions) {
            if (tx.type == TxType.expense) {
              final label = tx.categoryName ?? 'Other';
              byCat[label] = (byCat[label] ?? 0) + tx.amount;
            }
          }
          final ranked = byCat.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value));

          return ListView(
            padding: const EdgeInsets.all(AppTokens.pagePadding),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Monthly Income',
                              style: TextStyle(color: colors.textSecondary),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              InrFormat.format(summary.monthlyIncome),
                              style: TextStyle(
                                color: colors.accentGreen,
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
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
                              'Monthly Expense',
                              style: TextStyle(color: colors.textSecondary),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              InrFormat.format(summary.monthlyExpense),
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'Expense Breakdown',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 10),
              if (ranked.isEmpty)
                Text(
                  'No expense data available.',
                  style: TextStyle(color: colors.textSecondary),
                )
              else
                ...ranked.map(
                  (entry) => Card(
                    child: ListTile(
                      title: Text(
                        entry.key,
                        style: TextStyle(color: colors.textPrimary),
                      ),
                      trailing: Text(
                        InrFormat.format(entry.value),
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
      ),
    );
  }
}

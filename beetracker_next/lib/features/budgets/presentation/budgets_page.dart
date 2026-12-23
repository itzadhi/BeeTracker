import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/inr_format.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../transactions/presentation/finance_providers.dart';

class BudgetsPage extends ConsumerWidget {
  const BudgetsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.beeColors;
    final budgetsAsync = ref.watch(budgetsProvider);

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(title: const Text('Budgets')),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _addBudget(context, ref),
        child: const Icon(Icons.add),
      ),
      body: budgetsAsync.when(
        data: (items) {
          if (items.isEmpty) {
            return Center(
              child: Text(
                'No budgets configured yet.',
                style: TextStyle(color: colors.textSecondary),
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(AppTokens.pagePadding),
            itemCount: items.length,
            itemBuilder: (_, i) {
              final b = items[i];
              return Card(
                child: ListTile(
                  title: Text(
                    '${b.period.toUpperCase()} BUDGET',
                    style: TextStyle(color: colors.textPrimary),
                  ),
                  trailing: Text(
                    InrFormat.format(b.amount),
                    style: TextStyle(
                      color: colors.accentGreen,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              );
            },
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Could not load budgets.',
                style: TextStyle(color: colors.danger),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => ref.invalidate(budgetsProvider),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _addBudget(BuildContext context, WidgetRef ref) async {
    final ctrl = TextEditingController();
    final amountStr = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Monthly Budget (INR)'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            prefixText: '₹ ',
            hintText: '15000',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    final amount = double.tryParse(amountStr ?? '');
    if (amount == null || amount <= 0) return;
    final userId = ref.read(authControllerProvider).userId;
    final ledgers = ref.read(ledgersProvider).value ?? const [];
    final ledgerId =
        ref.read(selectedLedgerIdProvider) ?? ledgers.firstOrNull?.id;
    if (userId == null || ledgerId == null) return;
    await ref
        .read(financeRepositoryProvider)
        .saveBudget(
          userId: userId,
          ledgerId: ledgerId,
          period: 'monthly',
          amount: amount,
        );
    ref.invalidate(budgetsProvider);
  }
}

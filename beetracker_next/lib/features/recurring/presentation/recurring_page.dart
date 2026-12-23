import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/inr_format.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../transactions/domain/models.dart';
import '../../transactions/presentation/finance_providers.dart';

class RecurringPage extends ConsumerWidget {
  const RecurringPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.beeColors;
    final recurringAsync = ref.watch(recurringProvider);

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(title: const Text('Recurring Bills')),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _addRecurring(context, ref),
        child: const Icon(Icons.add),
      ),
      body: recurringAsync.when(
        data: (items) {
          if (items.isEmpty) {
            return Center(
              child: Text(
                'No recurring bills scheduled.',
                style: TextStyle(color: colors.textSecondary),
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(AppTokens.pagePadding),
            itemCount: items.length,
            itemBuilder: (_, i) {
              final r = items[i];
              return Card(
                child: ListTile(
                  title: Text(
                    r.note?.isNotEmpty == true ? r.note! : r.rrule,
                    style: TextStyle(color: colors.textPrimary),
                  ),
                  subtitle: Text(
                    r.rrule,
                    style: TextStyle(color: colors.textSecondary),
                  ),
                  trailing: Text(
                    InrFormat.format(r.amount),
                    style: TextStyle(
                      color: colors.textPrimary,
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
                'Could not load recurring bills.',
                style: TextStyle(color: colors.danger),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => ref.invalidate(recurringProvider),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _addRecurring(BuildContext context, WidgetRef ref) async {
    final noteCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New Monthly Bill'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: noteCtrl,
              decoration: const InputDecoration(hintText: 'Bill name'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: amountCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                prefixText: '₹ ',
                hintText: 'Amount',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    final note = noteCtrl.text.trim();
    final amount = double.tryParse(amountCtrl.text.trim());
    noteCtrl.dispose();
    amountCtrl.dispose();

    if (confirmed != true || amount == null || amount <= 0) return;
    final userId = ref.read(authControllerProvider).userId;
    final ledgers = ref.read(ledgersProvider).value ?? const [];
    final ledgerId =
        ref.read(selectedLedgerIdProvider) ?? ledgers.firstOrNull?.id;
    if (userId == null || ledgerId == null) return;
    await ref
        .read(financeRepositoryProvider)
        .saveRecurring(
          userId: userId,
          ledgerId: ledgerId,
          type: TxType.expense,
          amount: amount,
          frequency: 'monthly',
          note: note,
        );
    ref.invalidate(recurringProvider);
  }
}

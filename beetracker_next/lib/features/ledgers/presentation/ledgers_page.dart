import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../transactions/presentation/finance_providers.dart';

class LedgersPage extends ConsumerWidget {
  const LedgersPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.beeColors;
    final ledgersAsync = ref.watch(ledgersProvider);
    final selectedId = ref.watch(selectedLedgerIdProvider);

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(title: const Text('Ledgers')),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _createLedgerDialog(context, ref),
        child: const Icon(Icons.add),
      ),
      body: ledgersAsync.when(
        data: (ledgers) => ListView.builder(
          padding: const EdgeInsets.all(AppTokens.pagePadding),
          itemCount: ledgers.length,
          itemBuilder: (_, i) {
            final ledger = ledgers[i];
            final active = ledger.id == selectedId;
            return Card(
              child: ListTile(
                title: Text(
                  ledger.name,
                  style: TextStyle(color: colors.textPrimary),
                ),
                subtitle: Text(
                  '${ledger.currency} · ${ledger.isShared ? 'Shared' : 'Personal'}',
                  style: TextStyle(color: colors.textSecondary),
                ),
                trailing: active
                    ? Icon(Icons.check_circle, color: colors.accentGreen)
                    : null,
                onTap: () => ref
                    .read(selectedLedgerIdProvider.notifier)
                    .select(active ? null : ledger.id),
              ),
            );
          },
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Could not load ledgers.',
                style: TextStyle(color: colors.danger),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => ref.invalidate(ledgersProvider),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _createLedgerDialog(BuildContext context, WidgetRef ref) async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New Ledger'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(hintText: 'Ledger name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (name == null || name.isEmpty) return;
    final userId = ref.read(authControllerProvider).userId;
    if (userId == null) return;
    await ref
        .read(financeRepositoryProvider)
        .createLedger(userId: userId, name: name);
    ref.invalidate(ledgersProvider);
  }
}

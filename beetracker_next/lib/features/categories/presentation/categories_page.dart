import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/bee_pulse_loader.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../transactions/domain/models.dart';
import '../../transactions/presentation/finance_providers.dart';

class CategoriesPage extends ConsumerStatefulWidget {
  const CategoriesPage({super.key});

  @override
  ConsumerState<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends ConsumerState<CategoriesPage> {
  TxType _kind = TxType.expense;

  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    final categoriesAsync = ref.watch(categoriesProvider);

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        title: const Text('Categories'),
        actions: [
          IconButton(
            tooltip: 'Migrate category transactions',
            onPressed: () => _openMigrateDialog(context),
            icon: const Icon(Icons.swap_horiz_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Add category',
        onPressed: () => _openAddDialog(context),
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(AppTokens.pagePadding),
            child: SegmentedButton<TxType>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: TxType.expense, label: Text('Expense')),
                ButtonSegment(value: TxType.income, label: Text('Income')),
              ],
              selected: {_kind},
              onSelectionChanged: (next) => setState(() => _kind = next.first),
            ),
          ),
          Expanded(
            child: categoriesAsync.when(
              loading: () => const Center(
                child: BeePulseLoader(label: 'Loading categories...'),
              ),
              error: (_, _) => Center(
                child: TextButton(
                  onPressed: () => ref.invalidate(categoriesProvider),
                  child: const Text('Retry'),
                ),
              ),
              data: (all) {
                final filtered = all.where((c) => c.kind == _kind).toList();
                if (filtered.isEmpty) {
                  return Center(
                    child: Text(
                      'No ${_kind.name} categories yet.',
                      style: TextStyle(color: colors.textSecondary),
                    ),
                  );
                }
                return ListView.builder(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppTokens.pagePadding,
                  ),
                  itemExtent: 64,
                  itemCount: filtered.length,
                  itemBuilder: (_, idx) {
                    final cat = filtered[idx];
                    return Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: colors.raised,
                          child: Icon(
                            Icons.category_outlined,
                            color: colors.textPrimary,
                            size: 18,
                          ),
                        ),
                        title: Text(
                          cat.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: colors.textPrimary),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openAddDialog(BuildContext context) async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('New ${_kind.name} Category'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(hintText: 'Category name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (name == null || name.isEmpty) return;

    final userId = ref.read(authControllerProvider).userId;
    if (userId == null) return;
    final repo = ref.read(financeRepositoryProvider);
    var ledgers = await repo.fetchLedgers(userId);
    if (ledgers.isEmpty) {
      await repo.createLedger(userId: userId, name: 'Personal');
      ledgers = await repo.fetchLedgers(userId);
    }
    final ledgerId = ref.read(selectedLedgerIdProvider) ?? ledgers.first.id;
    await repo.createCategory(
      userId: userId,
      ledgerId: ledgerId,
      name: name,
      kind: _kind,
    );
    ref.invalidate(categoriesProvider);
  }

  Future<void> _openMigrateDialog(BuildContext context) async {
    final userId = ref.read(authControllerProvider).userId;
    if (userId == null) return;
    final list = (await ref.read(categoriesProvider.future))
        .where((c) => c.kind == _kind)
        .toList();
    if (list.length < 2 || !context.mounted) return;

    var fromId = list.first.id;
    var toId = list.last.id;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Migrate Transactions'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: fromId,
                decoration: const InputDecoration(labelText: 'From'),
                items: list
                    .map(
                      (c) => DropdownMenuItem(value: c.id, child: Text(c.name)),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setModalState(() => fromId = v);
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: toId,
                decoration: const InputDecoration(labelText: 'To'),
                items: list
                    .map(
                      (c) => DropdownMenuItem(value: c.id, child: Text(c.name)),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setModalState(() => toId = v);
                },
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
              child: const Text('Move'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || fromId == toId) return;
    final moved = await ref
        .read(financeRepositoryProvider)
        .migrateCategoryTransactions(
          userId: userId,
          fromCategoryId: fromId,
          toCategoryId: toId,
        );
    ref.invalidate(homeSummaryProvider);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Moved $moved transaction(s).')));
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../transactions/domain/models.dart';
import '../../transactions/presentation/finance_providers.dart';

class DataManagementPage extends ConsumerWidget {
  const DataManagementPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.beeColors;
    final userId = ref.watch(authControllerProvider.select((s) => s.userId));

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppTokens.pagePadding),
          children: [
            Row(
              children: [
                IconButton(
                  onPressed: () => context.pop(),
                  style: IconButton.styleFrom(
                    backgroundColor: colors.card,
                    fixedSize: const Size(44, 44),
                  ),
                  icon: Icon(Icons.arrow_back, color: colors.textPrimary),
                ),
                const SizedBox(width: 12),
                Text(
                  'Data Management',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              'When restoring data, import attachments first, then import ledger records (CSV or Cloud Sync).',
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 20),
            Text(
              'Transactions',
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 8),
            Container(
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
              ),
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(
                      Icons.archive_outlined,
                      color: colors.textPrimary,
                    ),
                    title: const Text('Import & Export Data'),
                    subtitle: const Text('CSV backup and ledger import'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.push('/import-export'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'Categories and tags',
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 8),
            Container(
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
              ),
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(
                      Icons.category_outlined,
                      color: colors.textPrimary,
                    ),
                    title: const Text('Category Management'),
                    subtitle: const Text('Add custom categories'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _openAddCategoryDialog(context, ref, userId),
                  ),
                  Divider(height: 1, color: colors.divider),
                  ListTile(
                    leading: Icon(
                      Icons.swap_horiz_rounded,
                      color: colors.textPrimary,
                    ),
                    title: const Text('Category Migration'),
                    subtitle: const Text('Move records between categories'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () =>
                        _openMigrateCategoryDialog(context, ref, userId),
                  ),
                  Divider(height: 1, color: colors.divider),
                  ListTile(
                    leading: Icon(
                      Icons.label_outline_rounded,
                      color: colors.textPrimary,
                    ),
                    title: const Text('Tags'),
                    subtitle: const Text('Manage transaction tags'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _openTagsSheet(context, ref, userId),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'Configuration and storage',
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 8),
            Container(
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
              ),
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(
                      Icons.cleaning_services_outlined,
                      color: colors.textPrimary,
                    ),
                    title: const Text('Data Cleanup'),
                    subtitle: const Text('Remove deleted local records'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () async {
                      if (userId == null) return;
                      final removed = await ref
                          .read(financeRepositoryProvider)
                          .cleanupOrphanData(userId);
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Cleaned $removed orphan record(s).'),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openAddCategoryDialog(
    BuildContext context,
    WidgetRef ref,
    String? userId,
  ) async {
    if (userId == null) return;
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New Expense Category'),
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
    final ledgers = ref.read(ledgersProvider).value ?? const [];
    final ledgerId =
        ref.read(selectedLedgerIdProvider) ?? ledgers.firstOrNull?.id ?? '';
    if (ledgerId.isEmpty) return;
    await ref
        .read(financeRepositoryProvider)
        .createCategory(
          userId: userId,
          ledgerId: ledgerId,
          name: name,
          kind: TxType.expense,
        );
    ref.invalidate(categoriesProvider);
  }

  Future<void> _openMigrateCategoryDialog(
    BuildContext context,
    WidgetRef ref,
    String? userId,
  ) async {
    if (userId == null) return;
    final categories = await ref.read(categoriesProvider.future);
    if (categories.length < 2 || !context.mounted) return;
    final moved = await ref
        .read(financeRepositoryProvider)
        .migrateCategoryTransactions(
          userId: userId,
          fromCategoryId: categories.last.id,
          toCategoryId: categories.first.id,
        );
    if (!context.mounted) return;
    ref.invalidate(homeSummaryProvider);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Moved $moved transaction(s) from ${categories.last.name} to ${categories.first.name}.',
        ),
      ),
    );
  }

  Future<void> _openTagsSheet(
    BuildContext context,
    WidgetRef ref,
    String? userId,
  ) async {
    if (userId == null) return;
    final tags = await ref.read(financeRepositoryProvider).fetchTags(userId);
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Your Tags',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              if (tags.isEmpty)
                const Text('No tags created yet.')
              else
                ...tags.map(
                  (t) => ListTile(
                    title: Text(t['name']?.toString() ?? ''),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        await ref
                            .read(financeRepositoryProvider)
                            .deleteTag(
                              userId: userId,
                              tagId: t['id'].toString(),
                            );
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

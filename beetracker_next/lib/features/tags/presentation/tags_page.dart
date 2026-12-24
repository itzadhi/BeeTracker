import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/bee_pulse_loader.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../transactions/presentation/finance_providers.dart';

final tagsProvider = FutureProvider<List<Map<String, Object?>>>((ref) async {
  final userId = ref.watch(authControllerProvider.select((s) => s.userId));
  if (userId == null) return const [];
  return ref.watch(financeRepositoryProvider).fetchTags(userId);
});

class TagsPage extends ConsumerWidget {
  const TagsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.beeColors;
    final tagsAsync = ref.watch(tagsProvider);

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(title: const Text('Tags')),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Add tag',
        onPressed: () => _openAddTagDialog(context, ref),
        child: const Icon(Icons.add),
      ),
      body: tagsAsync.when(
        loading: () =>
            const Center(child: BeePulseLoader(label: 'Loading tags...')),
        error: (_, _) => Center(
          child: TextButton(
            onPressed: () => ref.invalidate(tagsProvider),
            child: const Text('Retry'),
          ),
        ),
        data: (tags) {
          if (tags.isEmpty) {
            return Center(
              child: Text(
                'No tags created yet. Tap + to add one.',
                style: TextStyle(color: colors.textSecondary),
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(AppTokens.pagePadding),
            itemExtent: 64,
            itemCount: tags.length,
            itemBuilder: (_, idx) {
              final tag = tags[idx];
              return Card(
                child: ListTile(
                  leading: Icon(
                    Icons.label_outline_rounded,
                    color: colors.accentGreen,
                  ),
                  title: Text(
                    tag['name']?.toString() ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: colors.textPrimary),
                  ),
                  trailing: IconButton(
                    tooltip: 'Delete tag',
                    icon: Icon(Icons.delete_outline, color: colors.danger),
                    onPressed: () async {
                      final userId = ref.read(authControllerProvider).userId;
                      if (userId == null) return;
                      await ref
                          .read(financeRepositoryProvider)
                          .deleteTag(
                            userId: userId,
                            tagId: tag['id'].toString(),
                          );
                      ref.invalidate(tagsProvider);
                    },
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _openAddTagDialog(BuildContext context, WidgetRef ref) async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New Tag'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(hintText: 'Tag name'),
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
    await repo.createTag(userId: userId, ledgerId: ledgerId, name: name);
    ref.invalidate(tagsProvider);
  }
}

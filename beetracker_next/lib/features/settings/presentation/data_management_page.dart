import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../auth/presentation/auth_controller.dart';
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
              child: ListTile(
                leading: Icon(
                  Icons.archive_outlined,
                  color: colors.textPrimary,
                ),
                title: const Text('Import & Export Data'),
                subtitle: const Text('CSV backup and ledger import'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/import-export'),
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
                    subtitle: const Text('Add custom categories & migrate'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.push('/categories'),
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
                    onTap: () => context.push('/tags'),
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
              child: ListTile(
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
            ),
          ],
        ),
      ),
    );
  }
}

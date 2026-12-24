import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/money.dart';
import '../../../shared/widgets/bee_pulse_loader.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../transactions/domain/models.dart';
import '../../transactions/presentation/finance_providers.dart';

final accountsProvider = FutureProvider<List<AccountModel>>((ref) async {
  final userId = ref.watch(authControllerProvider.select((s) => s.userId));
  if (userId == null) return const [];
  final ledgerId = ref.watch(selectedLedgerIdProvider);
  return ref
      .watch(financeRepositoryProvider)
      .fetchAccounts(userId, ledgerId: ledgerId);
});

class AccountsPage extends ConsumerWidget {
  const AccountsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.beeColors;
    final accountsAsync = ref.watch(accountsProvider);

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(title: const Text('Accounts & Net Worth')),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _openAddAccountDialog(context, ref),
        tooltip: 'Add account',
        child: const Icon(Icons.add),
      ),
      body: accountsAsync.when(
        loading: () =>
            const Center(child: BeePulseLoader(label: 'Loading accounts...')),
        error: (err, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Could not load accounts.',
                style: TextStyle(color: colors.danger),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => ref.invalidate(accountsProvider),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
        data: (accounts) {
          final netWorth = accounts
              .where((a) => a.includeInNetWorth)
              .fold<Money>(
                Money.zero,
                (sum, a) => sum + Money.fromRupees(a.balance),
              );

          return ListView(
            padding: const EdgeInsets.all(AppTokens.pagePadding),
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: colors.card,
                  borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Total Net Worth',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      netWorth.format(forceDecimals: true),
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              if (accounts.isEmpty)
                Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: colors.card,
                    borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                  ),
                  child: Text(
                    'No accounts yet. Tap + to add your cash, bank, or wallet account.',
                    style: TextStyle(color: colors.textSecondary),
                  ),
                )
              else
                ...accounts.map(
                  (account) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Card(
                      child: ListTile(
                        minTileHeight: 68,
                        leading: CircleAvatar(
                          backgroundColor: colors.raised,
                          child: Icon(
                            _iconForType(account.type),
                            color: colors.textPrimary,
                            size: 20,
                          ),
                        ),
                        title: Text(
                          account.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          account.type.toUpperCase(),
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                        trailing: Text(
                          Money.fromRupees(account.balance)
                              .format(forceDecimals: true),
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  IconData _iconForType(String type) {
    return switch (type) {
      'bank' => Icons.account_balance_outlined,
      'credit' => Icons.credit_card_outlined,
      'ewallet' => Icons.account_balance_wallet_outlined,
      'investment' => Icons.trending_up_rounded,
      _ => Icons.payments_outlined,
    };
  }

  Future<void> _openAddAccountDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final nameCtrl = TextEditingController();
    final balanceCtrl = TextEditingController(text: '0');
    var type = 'bank';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('New Account'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(hintText: 'Account name'),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: type,
                items: const [
                  DropdownMenuItem(value: 'cash', child: Text('Cash')),
                  DropdownMenuItem(value: 'bank', child: Text('Bank')),
                  DropdownMenuItem(value: 'credit', child: Text('Credit Card')),
                  DropdownMenuItem(value: 'ewallet', child: Text('Wallet')),
                  DropdownMenuItem(
                    value: 'investment',
                    child: Text('Investment'),
                  ),
                ],
                onChanged: (val) {
                  if (val != null) setModalState(() => type = val);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: balanceCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  prefixText: '₹ ',
                  hintText: '0.00',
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
      ),
    );

    final name = nameCtrl.text.trim();
    final balance = double.tryParse(balanceCtrl.text.trim()) ?? 0.0;
    nameCtrl.dispose();
    balanceCtrl.dispose();

    if (confirmed != true || name.isEmpty) return;
    final userId = ref.read(authControllerProvider).userId;
    if (userId == null) return;
    final repo = ref.read(financeRepositoryProvider);
    var ledgers = await repo.fetchLedgers(userId);
    if (ledgers.isEmpty) {
      await repo.createLedger(userId: userId, name: 'Personal');
      ledgers = await repo.fetchLedgers(userId);
    }
    final ledgerId = ref.read(selectedLedgerIdProvider) ?? ledgers.first.id;
    await repo.createAccount(
      userId: userId,
      ledgerId: ledgerId,
      name: name,
      type: type,
      openingBalance: balance,
    );
    ref.invalidate(accountsProvider);
  }
}

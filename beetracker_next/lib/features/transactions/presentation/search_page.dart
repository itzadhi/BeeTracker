import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/inr_format.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/models.dart';
import 'finance_providers.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  final _queryCtrl = TextEditingController();
  TxType? _typeFilter;
  List<TransactionModel> _results = const [];
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_runSearch);
  }

  @override
  void dispose() {
    _queryCtrl.dispose();
    super.dispose();
  }

  Future<void> _runSearch() async {
    final userId = ref.read(authControllerProvider).userId;
    if (userId == null) return;
    setState(() => _loading = true);
    try {
      final list = await ref
          .read(financeRepositoryProvider)
          .fetchTransactions(
            userId: userId,
            ledgerId: ref.read(selectedLedgerIdProvider),
            query: _queryCtrl.text,
            type: _typeFilter,
            limit: 100,
          );
      if (mounted) setState(() => _results = list);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(title: const Text('Search')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(AppTokens.pagePadding),
            child: Column(
              children: [
                TextField(
                  controller: _queryCtrl,
                  onChanged: (_) => _runSearch(),
                  style: TextStyle(color: colors.textPrimary),
                  decoration: const InputDecoration(
                    hintText: 'Search notes or categories',
                    prefixIcon: Icon(Icons.search_rounded),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    FilterChip(
                      label: const Text('All'),
                      selected: _typeFilter == null,
                      onSelected: (_) {
                        setState(() => _typeFilter = null);
                        _runSearch();
                      },
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: const Text('Expense'),
                      selected: _typeFilter == TxType.expense,
                      onSelected: (_) {
                        setState(() => _typeFilter = TxType.expense);
                        _runSearch();
                      },
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: const Text('Income'),
                      selected: _typeFilter == TxType.income,
                      onSelected: (_) {
                        setState(() => _typeFilter = TxType.income);
                        _runSearch();
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView.builder(
                    itemCount: _results.length,
                    itemExtent: 68,
                    itemBuilder: (_, idx) {
                      final tx = _results[idx];
                      final isExpense = tx.type == TxType.expense;
                      return ListTile(
                        title: Text(
                          tx.note?.isNotEmpty == true
                              ? tx.note!
                              : (tx.categoryName ?? tx.type.name),
                          style: TextStyle(color: colors.textPrimary),
                        ),
                        trailing: Text(
                          isExpense
                              ? InrFormat.formatExpense(tx.amount)
                              : InrFormat.format(tx.amount, showSign: true),
                          style: TextStyle(
                            color: isExpense
                                ? colors.textPrimary
                                : colors.accentGreen,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        onTap: () => context.push(
                          '/editor?type=${tx.type.name}&id=${tx.id}',
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

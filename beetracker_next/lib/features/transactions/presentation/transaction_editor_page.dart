import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/models.dart';
import 'finance_providers.dart';

class TransactionEditorPage extends ConsumerStatefulWidget {
  const TransactionEditorPage({
    super.key,
    required this.initialType,
    this.transactionId,
  });

  final String initialType;
  final String? transactionId;

  @override
  ConsumerState<TransactionEditorPage> createState() =>
      _TransactionEditorPageState();
}

class _TransactionEditorPageState extends ConsumerState<TransactionEditorPage> {
  final _amountCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  late TxType _type;
  String? _categoryId;
  DateTime _occurredAt = DateTime.now();
  bool _saving = false;
  bool _loadedExisting = false;

  @override
  void initState() {
    super.initState();
    _type = switch (widget.initialType) {
      'income' => TxType.income,
      'transfer' => TxType.transfer,
      _ => TxType.expense,
    };
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadExistingIfNeeded() async {
    if (_loadedExisting || widget.transactionId == null) return;
    _loadedExisting = true;
    final userId = ref.read(authControllerProvider).userId;
    if (userId == null) return;
    final items = await ref
        .read(financeRepositoryProvider)
        .fetchTransactions(userId: userId, limit: 200);
    final match = items.where((t) => t.id == widget.transactionId).firstOrNull;
    if (match == null || !mounted) return;
    setState(() {
      _type = match.type;
      _amountCtrl.text = match.amount.toStringAsFixed(0);
      _noteCtrl.text = match.note ?? '';
      _categoryId = match.categoryId;
      _occurredAt = match.occurredAt;
    });
  }

  Future<void> _save() async {
    final amount = double.tryParse(_amountCtrl.text.trim());
    if (amount == null || amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid amount greater than 0')),
      );
      return;
    }

    final userId = ref.read(authControllerProvider).userId;
    final ledgers = ref.read(ledgersProvider).value ?? const [];
    final ledgerId =
        ref.read(selectedLedgerIdProvider) ?? ledgers.firstOrNull?.id;
    if (userId == null || ledgerId == null) return;

    setState(() => _saving = true);
    try {
      await ref
          .read(financeRepositoryProvider)
          .saveTransaction(
            userId: userId,
            ledgerId: ledgerId,
            type: _type,
            amount: amount,
            occurredAt: _occurredAt,
            existingId: widget.transactionId,
            categoryId: _categoryId,
            note: _noteCtrl.text,
          );
      ref.invalidate(homeSummaryProvider);
      if (!mounted) return;
      context.pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final txId = widget.transactionId;
    final userId = ref.read(authControllerProvider).userId;
    if (txId == null || userId == null) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(financeRepositoryProvider)
          .deleteTransaction(userId: userId, transactionId: txId);
      ref.invalidate(homeSummaryProvider);
      if (!mounted) return;
      context.pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    final categories = (ref.watch(categoriesProvider).value ?? const [])
        .where((c) => c.kind == _type)
        .toList();
    if (!_loadedExisting && widget.transactionId != null) {
      Future<void>.microtask(_loadExistingIfNeeded);
    }

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        title: Text(
          widget.transactionId == null ? 'Add Transaction' : 'Edit Transaction',
        ),
        actions: [
          if (widget.transactionId != null)
            IconButton(
              onPressed: _saving ? null : _delete,
              icon: Icon(Icons.delete_outline_rounded, color: colors.danger),
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppTokens.pagePadding),
          children: [
            SegmentedButton<TxType>(
              segments: const [
                ButtonSegment(value: TxType.expense, label: Text('Expense')),
                ButtonSegment(value: TxType.income, label: Text('Income')),
                ButtonSegment(value: TxType.transfer, label: Text('Transfer')),
              ],
              selected: {_type},
              onSelectionChanged: (next) {
                setState(() {
                  _type = next.first;
                  _categoryId = null;
                });
              },
            ),
            const SizedBox(height: 18),
            Text(
              'Amount (INR)',
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _amountCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 28,
                fontWeight: FontWeight.w600,
              ),
              decoration: const InputDecoration(
                prefixText: '₹ ',
                hintText: '0',
              ),
            ),
            const SizedBox(height: 18),
            if (categories.isNotEmpty) ...[
              Text(
                'Category',
                style: TextStyle(color: colors.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: categories.map((cat) {
                  return ChoiceChip(
                    label: Text(cat.name),
                    selected: _categoryId == cat.id,
                    onSelected: (_) => setState(() {
                      _categoryId = _categoryId == cat.id ? null : cat.id;
                    }),
                  );
                }).toList(),
              ),
              const SizedBox(height: 18),
            ],
            Text(
              'Note',
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _noteCtrl,
              style: TextStyle(color: colors.textPrimary),
              decoration: const InputDecoration(hintText: 'Optional note'),
            ),
            const SizedBox(height: 18),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                Icons.calendar_today_outlined,
                color: colors.textPrimary,
              ),
              title: Text(DateFormat('d MMM yyyy').format(_occurredAt)),
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _occurredAt,
                  firstDate: DateTime(2015),
                  lastDate: DateTime(2100),
                );
                if (picked != null && mounted) {
                  setState(() {
                    _occurredAt = DateTime(
                      picked.year,
                      picked.month,
                      picked.day,
                      _occurredAt.hour,
                      _occurredAt.minute,
                    );
                  });
                }
              },
            ),
            const SizedBox(height: 24),
            SizedBox(
              height: 48,
              child: ElevatedButton(
                onPressed: _saving ? null : _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor: colors.textPrimary,
                  foregroundColor: colors.background,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                  ),
                ),
                child: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Save'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/inr_format.dart';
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
  final _noteCtrl = TextEditingController();
  late TxType _type;
  String _expression = '0';
  String? _categoryId;
  String? _fromAccountId;
  String? _toAccountId;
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
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadExistingIfNeeded() async {
    if (_loadedExisting || widget.transactionId == null) return;
    _loadedExisting = true;
    final userId = ref.read(authControllerProvider).userId;
    if (userId == null) return;
    final match = await ref
        .read(financeRepositoryProvider)
        .fetchTransactionById(userId, widget.transactionId!);
    if (match == null || !mounted) return;
    setState(() {
      _type = match.type;
      _expression = match.amount.toStringAsFixed(
        match.amount == match.amount.roundToDouble() ? 0 : 2,
      );
      _noteCtrl.text = match.note ?? '';
      _categoryId = match.categoryId;
      _fromAccountId = match.accountId;
      _toAccountId = match.targetAccountId;
      _occurredAt = match.occurredAt;
    });
  }

  double _evaluateExpression(String expr) {
    final cleaned = expr.replaceAll('×', '*').replaceAll('÷', '/').trim();
    if (cleaned.isEmpty) return 0;
    final direct = double.tryParse(cleaned);
    if (direct != null) return direct;

    // Evaluate simple left-to-right + - * / expressions safely.
    final tokens = RegExp(r'(\d+(?:\.\d+)?|[+\-*/])')
        .allMatches(cleaned)
        .map((m) => m.group(0)!)
        .toList();
    if (tokens.isEmpty) return 0;
    var acc = double.tryParse(tokens.first) ?? 0;
    for (var i = 1; i + 1 < tokens.length; i += 2) {
      final op = tokens[i];
      final rhs = double.tryParse(tokens[i + 1]) ?? 0;
      switch (op) {
        case '+':
          acc += rhs;
        case '-':
          acc -= rhs;
        case '*':
          acc *= rhs;
        case '/':
          if (rhs != 0) acc /= rhs;
      }
    }
    return acc < 0 ? 0 : acc;
  }

  void _onKeyTap(String key) {
    setState(() {
      if (key == '⌫') {
        _expression = _expression.length <= 1
            ? '0'
            : _expression.substring(0, _expression.length - 1);
        return;
      }
      if (key == '=') {
        final result = _evaluateExpression(_expression);
        final paise = InrFormat.toPaise(result);
        _expression = (paise % 100 == 0)
            ? (paise ~/ 100).toString()
            : (paise / 100.0).toStringAsFixed(2);
        return;
      }
      const ops = {'+', '-', '×', '÷'};
      if (ops.contains(key)) {
        final last = _expression[_expression.length - 1];
        if (ops.contains(last)) {
          _expression =
              '${_expression.substring(0, _expression.length - 1)}$key';
        } else {
          _expression = '$_expression$key';
        }
        return;
      }
      if (key == '.') {
        final parts = _expression.split(RegExp(r'[+\-×÷]'));
        if (parts.last.contains('.')) return;
        _expression = '$_expression.';
        return;
      }
      if (_expression == '0') {
        _expression = key;
      } else {
        _expression = '$_expression$key';
      }
    });
  }

  Future<void> _save({bool addAnother = false}) async {
    final amount = _evaluateExpression(_expression);
    if (InrFormat.toPaise(amount) <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter an amount greater than ₹0.')),
      );
      return;
    }

    final userId = ref.read(authControllerProvider).userId;
    if (userId == null) return;

    setState(() => _saving = true);
    try {
      final repo = ref.read(financeRepositoryProvider);
      var ledgerId =
          ref.read(selectedLedgerIdProvider) ??
          (ref.read(ledgersProvider).value ?? const []).firstOrNull?.id;
      if (ledgerId == null) {
        var ledgers = await repo.fetchLedgers(userId);
        if (ledgers.isEmpty) {
          await repo.createLedger(userId: userId, name: 'Personal');
          ledgers = await repo.fetchLedgers(userId);
        }
        ledgerId = ledgers.first.id;
        ref.invalidate(ledgersProvider);
      }

      await repo.saveTransaction(
        userId: userId,
        ledgerId: ledgerId,
        type: _type,
        amount: InrFormat.toPaise(amount) / 100.0,
        occurredAt: _occurredAt,
        existingId: addAnother ? null : widget.transactionId,
        categoryId: _type == TxType.transfer ? null : _categoryId,
        accountId: _fromAccountId,
        targetAccountId: _type == TxType.transfer ? _toAccountId : null,
        note: _noteCtrl.text,
      );
      ref.invalidate(homeSummaryProvider);
      unawaited(ref.read(authControllerProvider.notifier).runSync());
      if (!mounted) return;
      if (addAnother) {
        setState(() {
          _expression = '0';
          _noteCtrl.clear();
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Saved. Ready for next entry.')),
        );
      } else {
        context.pop();
      }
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
    final ledgers = ref.watch(ledgersProvider).value ?? const [];
    final selectedLedgerId = ref.watch(selectedLedgerIdProvider);
    final ledgerName =
        ledgers
            .where((l) => l.id == selectedLedgerId)
            .map((l) => l.name)
            .firstOrNull ??
        ledgers.firstOrNull?.name ??
        'Personal';

    if (!_loadedExisting && widget.transactionId != null) {
      Future<void>.microtask(_loadExistingIfNeeded);
    }

    final evaluated = _evaluateExpression(_expression);
    final hasOp = RegExp(r'[+\-×÷]').hasMatch(_expression);

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => context.pop(),
                    style: IconButton.styleFrom(
                      backgroundColor: colors.card,
                      fixedSize: const Size(42, 42),
                    ),
                    icon: Icon(Icons.chevron_left, color: colors.textPrimary),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SegmentedButton<TxType>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: TxType.expense,
                          label: Text('Expense'),
                        ),
                        ButtonSegment(
                          value: TxType.income,
                          label: Text('Income'),
                        ),
                        ButtonSegment(
                          value: TxType.transfer,
                          label: Text('Transfer'),
                        ),
                      ],
                      selected: {_type},
                      onSelectionChanged: (next) {
                        setState(() {
                          _type = next.first;
                          _categoryId = null;
                        });
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (widget.transactionId != null)
                    IconButton(
                      onPressed: _saving ? null : _delete,
                      style: IconButton.styleFrom(
                        backgroundColor: colors.card,
                        fixedSize: const Size(42, 42),
                      ),
                      icon: Icon(
                        Icons.delete_outline_rounded,
                        color: colors.danger,
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppTokens.pagePadding,
                ),
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: colors.card,
                      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'INR',
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              ledgerName,
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          hasOp
                              ? '₹ $_expression'
                              : InrFormat.format(
                                  evaluated,
                                  forceDecimals: true,
                                ),
                          style: TextStyle(
                            fontSize: 30,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Calculate with + - × ÷',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (_type == TxType.transfer)
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: colors.card,
                        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                      ),
                      child: Column(
                        children: [
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              Icons.account_balance_wallet_outlined,
                              color: colors.textPrimary,
                            ),
                            title: Text(
                              _fromAccountId ?? 'Select From Account',
                              style: TextStyle(color: colors.textPrimary),
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => _pickAccount(isSource: true),
                          ),
                          Divider(color: colors.divider),
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              Icons.account_balance_outlined,
                              color: colors.textPrimary,
                            ),
                            title: Text(
                              _toAccountId ?? 'Select To Account',
                              style: TextStyle(color: colors.textPrimary),
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => _pickAccount(isSource: false),
                          ),
                        ],
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: colors.card,
                        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                      ),
                      child: GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: categories.length,
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 4,
                              mainAxisSpacing: 10,
                              crossAxisSpacing: 8,
                              childAspectRatio: 0.95,
                            ),
                        itemBuilder: (_, i) {
                          final cat = categories[i];
                          final selected = _categoryId == cat.id;
                          return InkWell(
                            onTap: () => setState(() => _categoryId = cat.id),
                            borderRadius: BorderRadius.circular(12),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? colors.settingsPurple
                                        : colors.raised,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Icon(
                                    Icons.category_outlined,
                                    size: 20,
                                    color: selected
                                        ? Colors.white
                                        : colors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  cat.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: selected
                                        ? colors.textPrimary
                                        : colors.textSecondary,
                                    fontWeight: selected
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: colors.card,
                      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                    ),
                    child: Column(
                      children: [
                        TextField(
                          controller: _noteCtrl,
                          style: TextStyle(color: colors.textPrimary),
                          decoration: const InputDecoration(
                            hintText: 'Note...',
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            prefixIcon: Icon(Icons.edit_outlined, size: 18),
                          ),
                        ),
                        Row(
                          children: [
                            TextButton.icon(
                              onPressed: () async {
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
                              icon: const Icon(Icons.calendar_today, size: 15),
                              label: Text(
                                DateFormat('MMM d HH:mm').format(_occurredAt),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            _CalculatorPad(
              saving: _saving,
              onKeyTap: _onKeyTap,
              onSaveAndAdd: () => _save(addAnother: true),
              onSave: () => _save(),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickAccount({required bool isSource}) async {
    final userId = ref.read(authControllerProvider).userId;
    if (userId == null) return;
    final accounts = await ref
        .read(financeRepositoryProvider)
        .fetchAccounts(userId);
    if (!mounted) return;
    final selected = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: accounts.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Text('No accounts found yet.'),
              )
            : ListView(
                shrinkWrap: true,
                children: accounts
                    .map(
                      (a) => ListTile(
                        title: Text(a.name),
                        trailing: Text(InrFormat.format(a.balance)),
                        onTap: () => Navigator.pop(ctx, a.name),
                      ),
                    )
                    .toList(),
              ),
      ),
    );
    if (selected != null && mounted) {
      setState(() {
        if (isSource) {
          _fromAccountId = selected;
        } else {
          _toAccountId = selected;
        }
      });
    }
  }
}

class _CalculatorPad extends StatelessWidget {
  const _CalculatorPad({
    required this.saving,
    required this.onKeyTap,
    required this.onSaveAndAdd,
    required this.onSave,
  });

  final bool saving;
  final ValueChanged<String> onKeyTap;
  final VoidCallback onSaveAndAdd;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    const rows = <List<String>>[
      ['7', '8', '9', '÷'],
      ['4', '5', '6', '×'],
      ['1', '2', '3', '-'],
      ['.', '0', '⌫', '+'],
    ];

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      color: colors.background,
      child: Column(
        children: [
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  for (var i = 0; i < row.length; i++) ...[
                    if (i > 0) const SizedBox(width: 6),
                    Expanded(
                      child: SizedBox(
                        height: 44,
                        child: Material(
                          color: i == 3
                              ? colors.settingsPurple.withValues(alpha: 0.16)
                              : colors.card,
                          borderRadius: BorderRadius.circular(10),
                          child: InkWell(
                            onTap: () => onKeyTap(row[i]),
                            borderRadius: BorderRadius.circular(10),
                            child: Center(
                              child: Text(
                                row[i],
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                  color: i == 3
                                      ? colors.settingsPurple
                                      : colors.textPrimary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 46,
                  child: OutlinedButton(
                    onPressed: saving ? null : onSaveAndAdd,
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: colors.border),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: const Text(
                      'Save & add',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              SizedBox(
                width: 68,
                height: 46,
                child: ElevatedButton(
                  onPressed: () => onKeyTap('='),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colors.raised,
                    foregroundColor: colors.textPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text('=', style: TextStyle(fontSize: 20)),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: SizedBox(
                  height: 46,
                  child: ElevatedButton(
                    onPressed: saving ? null : onSave,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colors.settingsPurple,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Save'),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

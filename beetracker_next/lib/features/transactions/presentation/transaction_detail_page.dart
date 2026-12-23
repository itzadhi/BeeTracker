import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/inr_format.dart';
import '../../../shared/widgets/bee_pulse_loader.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/models.dart';
import 'finance_providers.dart';

class TransactionDetailPage extends ConsumerStatefulWidget {
  const TransactionDetailPage({super.key, required this.transactionId});

  final String transactionId;

  @override
  ConsumerState<TransactionDetailPage> createState() =>
      _TransactionDetailPageState();
}

class _TransactionDetailPageState extends ConsumerState<TransactionDetailPage> {
  final GlobalKey _receiptKey = GlobalKey();
  bool _hideAmount = false;
  bool _sharing = false;

  Future<void> _copyAsNew(TransactionModel tx) async {
    final userId = ref.read(authControllerProvider).userId;
    if (userId == null) return;
    await ref
        .read(financeRepositoryProvider)
        .saveTransaction(
          userId: userId,
          ledgerId: tx.ledgerId,
          type: tx.type,
          amount: tx.amount,
          occurredAt: DateTime.now(),
          categoryId: tx.categoryId,
          accountId: tx.accountId,
          targetAccountId: tx.targetAccountId,
          note: tx.note,
        );
    ref.invalidate(homeSummaryProvider);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Copied as a new transaction.')),
    );
    context.pop();
  }

  Future<void> _generateReceipt() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      final boundary =
          _receiptKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 2.5);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) return;

      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/beetracker_receipt.png');
      await file.writeAsBytes(bytes.buffer.asUint8List());

      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path)], text: 'BeeTracker Bill Receipt'),
      );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    final userId = ref.watch(authControllerProvider.select((s) => s.userId));
    if (userId == null) {
      return const Scaffold(body: Center(child: BeePulseLoader()));
    }

    return FutureBuilder<TransactionModel?>(
      future: ref
          .read(financeRepositoryProvider)
          .fetchTransactionById(userId, widget.transactionId),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Scaffold(
            backgroundColor: colors.background,
            body: const Center(
              child: BeePulseLoader(label: 'Loading bill details...'),
            ),
          );
        }

        final tx = snapshot.data;
        if (tx == null) {
          return Scaffold(
            backgroundColor: colors.background,
            appBar: AppBar(title: const Text('Bill details')),
            body: Center(
              child: Text(
                'Transaction not found.',
                style: TextStyle(color: colors.textSecondary),
              ),
            ),
          );
        }

        final ledgers = ref.watch(ledgersProvider).value ?? const [];
        final ledgerName =
            ledgers
                .where((l) => l.id == tx.ledgerId)
                .map((l) => l.name)
                .firstOrNull ??
            'Personal';

        final isExpense = tx.type == TxType.expense;
        final amountText = _hideAmount
            ? '••••••'
            : (isExpense
                  ? InrFormat.formatExpense(tx.amount, forceDecimals: true)
                  : InrFormat.format(
                      tx.amount,
                      showSign: tx.type == TxType.income,
                      forceDecimals: true,
                    ));

        final typeLabel = switch (tx.type) {
          TxType.income => 'Income',
          TxType.expense => 'Expense',
          TxType.transfer => 'Transfer',
        };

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
                    Expanded(
                      child: Text(
                        'Bill details',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () =>
                          setState(() => _hideAmount = !_hideAmount),
                      style: IconButton.styleFrom(
                        backgroundColor: colors.card,
                        fixedSize: const Size(44, 44),
                      ),
                      icon: Icon(
                        _hideAmount
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        color: colors.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                RepaintBoundary(
                  key: _receiptKey,
                  child: Column(
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 26,
                        ),
                        decoration: BoxDecoration(
                          color: colors.card,
                          borderRadius: BorderRadius.circular(
                            AppTokens.radiusLg,
                          ),
                        ),
                        child: Column(
                          children: [
                            Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(
                                color: colors.raised,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Icon(
                                Icons.category_outlined,
                                color: colors.textPrimary,
                                size: 26,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              tx.categoryName ?? typeLabel,
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              amountText,
                              style: TextStyle(
                                fontSize: 32,
                                fontWeight: FontWeight.w700,
                                color: isExpense
                                    ? colors.textPrimary
                                    : colors.accentGreen,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '$typeLabel · INR',
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: colors.card,
                          borderRadius: BorderRadius.circular(
                            AppTokens.radiusMd,
                          ),
                        ),
                        child: Column(
                          children: [
                            _DetailRow(
                              label: 'Category',
                              value: tx.categoryName ?? typeLabel,
                            ),
                            Divider(height: 1, color: colors.divider),
                            _DetailRow(
                              label: 'Account',
                              value: tx.accountId == null
                                  ? 'No Account'
                                  : tx.accountId!,
                            ),
                            Divider(height: 1, color: colors.divider),
                            _DetailRow(label: 'Ledger', value: ledgerName),
                            Divider(height: 1, color: colors.divider),
                            _DetailRow(
                              label: 'Date',
                              value: DateFormat('yyyy.MM.dd HH:mm:ss')
                                  .format(tx.occurredAt),
                            ),
                            if (tx.note != null && tx.note!.isNotEmpty) ...[
                              Divider(height: 1, color: colors.divider),
                              _DetailRow(label: 'Note', value: tx.note!),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 50,
                        child: OutlinedButton.icon(
                          onPressed: () => _copyAsNew(tx),
                          style: OutlinedButton.styleFrom(
                            backgroundColor: colors.card,
                            side: BorderSide(color: colors.border),
                            foregroundColor: colors.textPrimary,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: const Icon(Icons.copy_rounded, size: 18),
                          label: const Text(
                            'Copy as new',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: SizedBox(
                        height: 50,
                        child: ElevatedButton.icon(
                          onPressed: () => context.push(
                            '/editor?type=${tx.type.name}&id=${tx.id}',
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: colors.settingsPurple,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: const Text('Edit'),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Center(
                  child: TextButton.icon(
                    onPressed: _sharing ? null : _generateReceipt,
                    icon: Icon(Icons.share_outlined, color: colors.textPrimary),
                    label: Text(
                      _sharing ? 'Generating...' : 'Generate receipt',
                      style: TextStyle(color: colors.textPrimary),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = context.beeColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(color: colors.textSecondary, fontSize: 14),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

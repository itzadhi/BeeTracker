import '../../ai/core/bill_info.dart';

/// Assembles related data of stored transactions into AI bill card data.
///
/// Bill cards need to display related data outside of the transaction itself (accounts, tags, categories, and currencies).
/// Centralizing this here allows edit backfilling and future card refreshes to maintain the same mapping rules.
BillInfo buildBillCardInfoFromTransaction({
  required double amount,
  required DateTime time,
  required String transactionType,
  required int ledgerId,
  String? note,
  String? category,
  String? account,
  String? fromAccount,
  String? toAccount,
  List<String>? tags,
  String? currency,
}) {
  final isTransfer = transactionType == 'transfer';
  return BillInfo(
    amount: amount,
    time: time,
    note: note,
    category: category,
    type: switch (transactionType) {
      'expense' => BillType.expense,
      'transfer' => BillType.transfer,
      _ => BillType.income,
    },
    account: isTransfer ? null : account,
    fromAccount: isTransfer ? fromAccount : null,
    toAccount: isTransfer ? toAccount : null,
    tags: tags,
    currency: currency,
    ledgerId: ledgerId,
    confidence: 1.0,
  );
}

import '../../ai/core/bill_info.dart';

/// AI Bookkeeping Application Layer - Unified Result.
///
/// Whether single or multiple, the [AiBookkeeper] outputs for all 5 invocation channels (chat / image / voice / auto-screenshot /
/// auto-text) return this structure. Channel layers only need to check
/// [success] / [isMulti] and then display the corresponding UI (toast / notification / card).
class BookkeepingResult {
  /// Bills successfully saved (with correct ledgerId / corrected category / account attached)
  final List<BillInfo> savedBills;

  /// Transaction IDs in 1-to-1 correspondence with [savedBills]
  final List<int> transactionIds;

  /// Number of entries skipped due to creation failure (amount already validated, failure reason usually DB exception)
  final int failedCount;

  /// Foreign currencies in this storage batch that "could not get exchange rate, temporarily recorded at 1:1" (deduplicated, sorted).
  ///
  /// Multi-currency fallback path (.docs/multi-currency-ai A5): automatic channels are unattended, missing exchange rates
  /// cannot block, so they must first record `nativeAmount = amount` and rely on the stats page L11 banner for supplementary conversion.
  /// Channels with UI (chat/voice/image selection) add a prompt line based on this; auto-screenshot/notification
  /// channels ignore it and only log.
  final List<String> unconvertedCurrencies;

  const BookkeepingResult({
    this.savedBills = const [],
    this.transactionIds = const [],
    this.failedCount = 0,
    this.unconvertedCurrencies = const [],
  });

  /// At least one entry successfully stored
  bool get success => transactionIds.isNotEmpty;

  /// Multiple entries
  bool get isMulti => transactionIds.length > 1;

  /// Total number of stored entries
  int get savedCount => transactionIds.length;

  /// Sum of absolute amounts of all bills (for notification/toast summary)
  double get totalAbsAmount =>
      savedBills.fold(0.0, (s, b) => s + (b.amount?.abs() ?? 0));

  /// First bill (for single-entry scenario display)
  BillInfo? get firstBill => savedBills.isEmpty ? null : savedBills.first;

  /// First transaction ID
  int? get firstTransactionId =>
      transactionIds.isEmpty ? null : transactionIds.first;

  /// Failure result factory
  static const BookkeepingResult empty = BookkeepingResult();
}

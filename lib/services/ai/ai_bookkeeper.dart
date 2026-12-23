import 'dart:io';

import '../../ai/core/ai_extraction_context.dart';
import '../../ai/core/ai_extraction_engine.dart';
import '../../ai/core/bill_info.dart';
import '../../ai/core/prompt_builder.dart';
import '../../data/repositories/base_repository.dart';
import '../../l10n/app_localizations.dart';
import '../../utils/shared_ledger_picker_filter.dart';
import '../billing/bill_creation_service.dart';
import '../system/logger_service.dart';
import 'bookkeeping_result.dart';

/// AI bookkeeping application layer (Layer 2).
///
/// Unified entry point for 5 invocation channels (chat / image / voice / auto-screenshot / auto-notification text).
/// Internally:
/// 1. Construct [AiExtractionContext] (fetch available user categories + same-currency accounts + custom prompt)
/// 2. Call base [AiExtractionEngine] to get `List<BillInfo>`
/// 3. Persist entry by entry via [BillCreationService.createFromBill]
/// 4. Aggregate into [BookkeepingResult] and return
///
/// Channel layers only need a single line call like `bookkeeper.fromText/fromImage/fromAudio(...)`,
/// avoiding repetitive boilerplate for "call extract -> createTx -> sync".
class AiBookkeeper {
  static const String _tag = 'AiBookkeeper';

  final BaseRepository _repo;
  final AiExtractionEngine _engine;
  final BillCreationService _persister;

  const AiBookkeeper({
    required BaseRepository repository,
    required AiExtractionEngine engine,
    required BillCreationService persister,
  })  : _repo = repository,
        _engine = engine,
        _persister = persister;

  /// Text bookkeeping (chat / auto-notification text)
  ///
  /// [billGuard] Pre-filter segment, passed as [PromptBuilder.billGuardForImage] for screenshot/auto paths,
  /// and empty string for proactive inputs like chat.
  Future<BookkeepingResult> fromText({
    required String text,
    required int ledgerId,
    required List<String> billingTypes,
    String billGuard = '',
    AppLocalizations? l10n,
  }) async {
    final bills = await extractTextBills(
        text: text, ledgerId: ledgerId, billGuard: billGuard);
    return persistBills(
        bills: bills,
        ledgerId: ledgerId,
        billingTypes: billingTypes,
        l10n: l10n);
  }

  Future<List<BillInfo>> extractTextBills(
      {required String text,
      required int ledgerId,
      String billGuard = '',
      BillInfo? entry}) async {
    final context = await AiExtractionContext.forLedger(
        repository: _repo, ledgerId: ledgerId);
    if (entry != null &&
        (context.customPromptTemplate?.trim().isEmpty ?? true)) {
      return [entry];
    }
    return _engine.extractFromText(text, context, billGuard: billGuard);
  }

  /// Image bookkeeping (album / camera / auto-screenshot)
  ///
  /// [billGuard] Pre-filter segment, passed as [PromptBuilder.billGuardForImage] for screenshot/auto paths,
  /// and empty string for manual image selection or proactive inputs.
  /// [onSaved] Callback invoked for each successfully saved entry (passing txId and its sequence index in the result),
  /// commonly used to attach image attachments to each entry — users expect multi-bill entries to trace back to the original image, so
  /// the default behavior is "**attach to every bill**" rather than just the first.
  Future<BookkeepingResult> fromImage({
    required File image,
    required int ledgerId,
    required List<String> billingTypes,
    String billGuard = '',
    AppLocalizations? l10n,
    Future<void> Function(int txId, int index)? onSaved,
    void Function()? onSaving,
  }) async {
    final context = await AiExtractionContext.forLedger(
      repository: _repo,
      ledgerId: ledgerId,
    );
    final bills =
        await _engine.extractFromImage(image, context, billGuard: billGuard);
    return persistBills(
      bills: bills,
      ledgerId: ledgerId,
      billingTypes: billingTypes,
      l10n: l10n,
      onSaved: onSaved,
      onSaving: onSaving,
    );
  }

  /// Voice bookkeeping. The second return value is the raw text recognized by STT (to help UI display
  /// "Unrecognized bill info: {text}" when bookkeeping fails).
  Future<({BookkeepingResult result, String? recognizedText})> fromAudio({
    required File audio,
    required int ledgerId,
    required List<String> billingTypes,
    AppLocalizations? l10n,
    void Function()? onSaving,
  }) async {
    final context = await AiExtractionContext.forLedger(
      repository: _repo,
      ledgerId: ledgerId,
    );
    final audioResult = await _engine.extractFromAudio(audio, context);
    final result = await persistBills(
      bills: audioResult.bills,
      ledgerId: ledgerId,
      billingTypes: billingTypes,
      l10n: l10n,
      onSaving: onSaving,
    );
    return (result: result, recognizedText: audioResult.recognizedText);
  }

  /// Speech-to-text only (shortcut first step, does not run extraction)
  Future<String?> speechToText(File audio) => _engine.speechToText(audio);

  // ============================================================
  // Internal: persist + aggregate results
  // ============================================================

  Future<BookkeepingResult> persistBills({
    required List<BillInfo> bills,
    required int ledgerId,
    required List<String> billingTypes,
    AppLocalizations? l10n,
    Future<void> Function(int txId, int index)? onSaved,
    void Function()? onSaving,
    Future<int?> Function(Future<int?> Function())? atomicBill,
    String? sourceText,
  }) async {
    if (bills.isEmpty) {
      return BookkeepingResult.empty;
    }

    // Progress feedback must never prevent the financial write.
    try {
      onSaving?.call();
    } catch (error, stack) {
      logger.error(_tag, 'Progress callback exception, bookkeeping unaffected', error, stack);
    }

    final saved = <BillInfo>[];
    final txIds = <int>[];
    var failed = 0;

    for (var i = 0; i < bills.length; i++) {
      final bill = bills[i].copyWith(ledgerId: ledgerId);
      try {
        Future<int?> save() => _persister.createFromBill(
              bill: bill,
              ledgerId: ledgerId,
              billingTypes: billingTypes,
              l10n: l10n,
              sourceText: bills.length == 1 ? sourceText : null,
            );
        final txId = await (atomicBill == null ? save() : atomicBill(save));
        if (txId == null) {
          failed++;
          logger.warning(_tag, 'Entry ${i + 1} creation failed: ${bill.toJson()}');
          continue;
        }

        // 1. **Prioritize** triggering the onSaved callback (mainly for saving image attachments).
        //    Placed before _enrichWithActualNames to shorten the attachment save time window —
        //    Under iOS background launch scenarios, the user might switch away / close the app at any time causing the process to be killed.
        //    Enrichment is for UI card display; if killed, only the name display is affected, not data
        //    integrity; attachments being killed means data loss.
        if (onSaved != null) {
          try {
            await onSaved(txId, txIds.length);
          } catch (e, st) {
            logger.error(_tag, 'onSaved callback exception, main flow unaffected', e, st);
          }
        }

        // 2. Query actual stored category / account names and backfill into BillInfo
        //    (for UI card display, avoiding AI raw names).
        //    Enrich has its own fallback so it won't throw, but even if it does, ensure savedBills/txIds lengths are aligned.
        BillInfo enriched;
        try {
          enriched = await _enrichWithActualNames(bill, txId);
        } catch (e, st) {
          logger.error(
              _tag, 'enrichWithActualNames exception, using AI raw BillInfo', e, st);
          enriched = bill;
        }
        saved.add(enriched);
        txIds.add(txId);
      } catch (e, st) {
        failed++;
        logger.error(_tag, 'Entry ${i + 1} creation exception', e, st);
      }
    }

    if (failed > 0) {
      logger.warning(_tag, 'Succeeded ${txIds.length} entries, failed $failed entries');
    }

    return BookkeepingResult(
      savedBills: List.unmodifiable(saved),
      transactionIds: List.unmodifiable(txIds),
      failedCount: failed,
      unconvertedCurrencies:
          List.unmodifiable(await _collectUnconverted(txIds, ledgerId)),
    );
  }

  /// Find "foreign currency and unconverted" currencies in this batch (A5). The judgment condition matches the L11 supplementary conversion banner:
  /// `currencyCode != ledger base currency && nativeAmount == amount`.
  Future<List<String>> _collectUnconverted(
      List<int> txIds, int ledgerId) async {
    if (txIds.isEmpty) return const [];
    try {
      final ledger = await _repo.getLedgerById(ledgerId);
      final base =
          ((ledger?.currency.isNotEmpty ?? false) ? ledger!.currency : 'INR')
              .toUpperCase();
      final codes = <String>{};
      for (final id in txIds) {
        final tx = await _repo.getTransactionById(id);
        if (tx == null) continue;
        final code = tx.currencyCode?.toUpperCase();
        if (code == null || code == base) continue;
        if (tx.nativeAmount == null || tx.nativeAmount == tx.amount) {
          codes.add(code);
        }
      }
      if (codes.isNotEmpty) {
        logger.info(_tag, 'Unconverted foreign currency: ${codes.join(",")}(temporarily recorded at 1:1, can be supplemented in stats page)');
      }
      return codes.toList()..sort();
    } catch (e, st) {
      // Only affects a hint line, must not affect bookkeeping results
      logger.warning(_tag, 'Failed to count unconverted currencies, ignored', st);
      logger.debug(_tag, 'Exception details: $e');
      return const [];
    }
  }

  /// Query actually stored category/account names and backfill into BillInfo. AI might give "milk tea"
  /// but BillCreationService might match "dining", the card should show the latter.
  Future<BillInfo> _enrichWithActualNames(BillInfo bill, int txId) async {
    try {
      final tx = await _repo.getTransactionById(txId);
      if (tx == null) return bill;
      String? actualCategory;
      String? actualAccount;
      if (tx.categoryId != null) {
        final cat = await _repo.getCategoryById(tx.categoryId!);
        actualCategory = cat?.name;
      } else if (tx.categorySyncIdOverride case final String syncId) {
        final shared =
            await _repo.getSharedSyntheticCategoriesForLedger(tx.ledgerId);
        actualCategory = shared[syntheticIdForSyncId(syncId)]?.name;
      }
      if (tx.accountId != null) {
        final acc = await _repo.getAccount(tx.accountId!);
        actualAccount = acc?.name;
      }
      return bill.copyWith(
        category: actualCategory ?? bill.category,
        account: actualAccount ?? bill.account,
      );
    } catch (e, st) {
      logger.error(_tag, 'Failed to backfill actual names, using AI raw names', e, st);
      return bill;
    }
  }
}

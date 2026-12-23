import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' as d;
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as path;
import 'package:uuid/uuid.dart';

import '../../db.dart';
import '../../../utils/month_range.dart';
import '../../../utils/shared_ledger_picker_filter.dart';
import '../../../models/note_history.dart';
import '../transaction_repository.dart';
import '../../../services/system/logger_service.dart';

typedef _TransactionRow = ({
  Transaction t,
  Category? category,
  Account? account,
  Account? toAccount
});

/// Local transaction repository implementation
/// Implemented based on Drift database
class LocalTransactionRepository implements TransactionRepository {
  final BeeDatabase db;

  LocalTransactionRepository(this.db);

  // Only active all-list subscribers share a complete snapshot. Entries are
  // evicted when their last listener leaves; no persistent per-ledger cache.
  final _allTransactionWatches = <int?, _AllTransactionWatch>{};

  @override
  Stream<List<Transaction>> watchRecentTransactions({
    required int ledgerId,
    int limit = 20,
  }) {
    return (db.select(db.transactions)
          ..where((t) => t.ledgerId.equals(ledgerId))
          ..orderBy([
            (t) => d.OrderingTerm(
                expression: t.happenedAt, mode: d.OrderingMode.desc)
          ])
          ..limit(limit))
        .watch();
  }

  /// Read custom monthly start day (1-28) for the ledger; falls back to 1 (natural month) if missing or query fails.
  /// — Watch streams are wrapped via Stream.fromFuture; throwing here causes the stream to permanently enter an error state.
  Future<int> _monthStartDayOf(int ledgerId) async {
    try {
      final row = await (db.select(db.ledgers)
            ..where((l) => l.id.equals(ledgerId)))
          .getSingleOrNull();
      return (row?.monthStartDay ?? 1).clamp(1, 28);
    } catch (_) {
      return 1;
    }
  }

  @override
  Stream<List<Transaction>> watchTransactionsInMonth({
    required int ledgerId,
    required DateTime month,
  }) {
    return Stream.fromFuture(_monthStartDayOf(ledgerId)).asyncExpand((sd) {
      final range = periodForLabel(month.year, month.month, sd);
      return (db.select(db.transactions)
            ..where((t) =>
                t.ledgerId.equals(ledgerId) &
                t.happenedAt.isBiggerOrEqualValue(range.start) &
                t.happenedAt.isSmallerThanValue(range.end))
            ..orderBy([
              (t) => d.OrderingTerm(
                  expression: t.happenedAt, mode: d.OrderingMode.desc)
            ]))
          .watch();
    });
  }

  /// Two aliases for the Drift `accounts` table — from account (`transactions.account_id`)
  /// and to account (`transactions.to_account_id`, transfer scenarios). Joining the same table twice in Drift
  /// must be distinguished using aliases, otherwise parsing reports "column reference ambiguous".
  late final $AccountsTable _fromAccountTable =
      db.alias(db.accounts, 'from_account');
  late final $AccountsTable _toAccountTable =
      db.alias(db.accounts, 'to_account');

  /// Standard triple LEFT JOIN for tx + category + from/to account. All list-style watches
  /// use this to avoid repeatedly writing joined tables.
  List<d.Join<d.HasResultSet, dynamic>> _txJoins() => [
        d.leftOuterJoin(db.categories,
            db.categories.id.equalsExp(db.transactions.categoryId)),
        d.leftOuterJoin(_fromAccountTable,
            _fromAccountTable.id.equalsExp(db.transactions.accountId)),
        d.leftOuterJoin(_toAccountTable,
            _toAccountTable.id.equalsExp(db.transactions.toAccountId)),
      ];

  @override
  Stream<
      List<
          ({
            Transaction t,
            Category? category,
            Account? account,
            Account? toAccount
          })>> watchTransactionsWithCategoryAll({
    int? ledgerId,
  }) {
    return Stream<List<_TransactionRow>>.multi((listener) {
      final watch = _allTransactionWatches.putIfAbsent(
          ledgerId,
          () => _AllTransactionWatch(
                db,
                (isCurrent) => _readAllTransactionSnapshot(ledgerId, isCurrent),
                (watch) {
                  if (identical(_allTransactionWatches[ledgerId], watch)) {
                    _allTransactionWatches.remove(ledgerId);
                  }
                },
              ));
      watch.attach(listener);
    }, isBroadcast: true);
  }

  /// Read the transactions and all referenced resources in one SQLite snapshot.
  /// A full JOIN repeats 11 category + 17*2 account columns for every row.
  /// Here each referenced entity is transported/mapped once, including hidden
  /// and historical accounts. Keep the original transaction ordering verbatim.
  Future<List<_TransactionRow>> _readAllTransactionSnapshot(
      int? ledgerId, bool Function() isCurrent) {
    void checkCurrent() {
      if (!isCurrent()) throw const _AllTransactionReadCancelled();
    }

    return db.transaction(() async {
      checkCurrent();
      final select = db.select(db.transactions);
      if (ledgerId != null) {
        select.where((t) => t.ledgerId.equals(ledgerId));
      }
      select.orderBy([
        (t) =>
            d.OrderingTerm(expression: t.happenedAt, mode: d.OrderingMode.desc)
      ]);
      final transactions = await select.get();
      checkCurrent();
      final categoryIds = <int>{};
      final accountIds = <int>{};
      for (final t in transactions) {
        if (t.categoryId != null) categoryIds.add(t.categoryId!);
        if (t.accountId != null) accountIds.add(t.accountId!);
        if (t.toAccountId != null) accountIds.add(t.toAccountId!);
      }
      final categories = <int, Category>{};
      final accounts = <int, Account>{};
      const batchSize = 400;
      final categoryKeys = categoryIds.toList(growable: false);
      for (var start = 0; start < categoryKeys.length; start += batchSize) {
        checkCurrent();
        final end = (start + batchSize).clamp(0, categoryKeys.length);
        final rows = await (db.select(db.categories)
              ..where((c) => c.id.isIn(categoryKeys.sublist(start, end))))
            .get();
        for (final row in rows) {
          categories[row.id] = row;
        }
      }
      final accountKeys = accountIds.toList(growable: false);
      for (var start = 0; start < accountKeys.length; start += batchSize) {
        checkCurrent();
        final end = (start + batchSize).clamp(0, accountKeys.length);
        final rows = await (db.select(db.accounts)
              ..where((a) => a.id.isIn(accountKeys.sublist(start, end))))
            .get();
        for (final row in rows) {
          accounts[row.id] = row;
        }
      }
      checkCurrent();
      final rows = transactions
          .map((t) => (
                t: t,
                category: categories[t.categoryId],
                account: accounts[t.accountId],
                toAccount: accounts[t.toAccountId],
              ))
          .toList();
      // Preserve the exact existing local-ID-first / shared fallback semantics.
      // This helper's reads must remain inside the same read transaction.
      final hydrated = await _hydrateSharedOverrides(rows);
      checkCurrent();
      return hydrated;
    });
  }

  /// §7 Shared ledger: merges the Drift main table stream with SharedLedger* table updates, re-running hydration and emitting on any change.
  ///
  /// When using q.watch() alone, Drift only tracks tables joined in the query (transactions /
  /// categories / accounts). If a SharedLedger* row is changed by the WS handler, the stream does not
  /// re-emit → tx tile shows old name/icon, inconsistent with the picker. We manually add two
  /// db.tableUpdates(SharedLedger{Categories,Accounts}) listeners here, re-hydrating with the previous
  /// Drift result and emitting when triggered.
  Stream<
      List<
          ({
            Transaction t,
            Category? category,
            Account? account,
            Account? toAccount
          })>> _watchTxJoinWithSharedHydration(d.JoinedSelectStatement q) {
    late StreamController<
        List<
            ({
              Transaction t,
              Category? category,
              Account? account,
              Account? toAccount
            })>> ctrl;
    StreamSubscription? txSub;
    StreamSubscription? sharedCatSub;
    StreamSubscription? sharedAccSub;
    List<d.TypedResult>? lastRows;

    Future<void> rehydrate() async {
      if (lastRows == null) return;
      final out = lastRows!
          .map((r) => (
                t: r.readTable(db.transactions),
                category: r.readTableOrNull(db.categories),
                account: r.readTableOrNull(_fromAccountTable),
                toAccount: r.readTableOrNull(_toAccountTable),
              ))
          .toList();
      final hydrated = await _hydrateSharedOverrides(out);
      if (!ctrl.isClosed) ctrl.add(hydrated);
    }

    ctrl = StreamController<
        List<
            ({
              Transaction t,
              Category? category,
              Account? account,
              Account? toAccount
            })>>(
      onListen: () {
        txSub = q.watch().listen((rows) {
          lastRows = rows;
          rehydrate();
        });
        sharedCatSub = db
            .tableUpdates(d.TableUpdateQuery.onTable(db.sharedLedgerCategories))
            .listen((_) => rehydrate());
        sharedAccSub = db
            .tableUpdates(d.TableUpdateQuery.onTable(db.sharedLedgerAccounts))
            .listen((_) => rehydrate());
      },
      onCancel: () async {
        await txSub?.cancel();
        await sharedCatSub?.cancel();
        await sharedAccSub?.cancel();
      },
    );
    return ctrl.stream;
  }

  /// §7 v25: Transactions recorded by Editor in a shared ledger cannot join category / account rows in the main table,
  /// fields are null. Here we query SharedLedger{Categories,Accounts} again by syncId,
  /// converting to synthetic entities for backfilling so the UI doesn't need to distinguish them.
  ///
  /// Combines category + from-account + to-account hydration: shares a single row scan; one batch query per category.
  Future<
      List<
          ({
            Transaction t,
            Category? category,
            Account? account,
            Account? toAccount
          })>> _hydrateSharedOverrides(
    List<
            ({
              Transaction t,
              Category? category,
              Account? account,
              Account? toAccount
            })>
        rows,
  ) async {
    // 1. Collect all syncIds that need back-lookup (category / from account / to account)
    final catSyncIds = <String>{};
    final accSyncIds = <String>{};
    for (final r in rows) {
      final cOv = r.t.categorySyncIdOverride;
      if (r.category == null && cOv != null && cOv.isNotEmpty) {
        catSyncIds.add(cOv);
      }
      final aOv = r.t.accountSyncIdOverride;
      if (r.account == null && aOv != null && aOv.isNotEmpty) {
        accSyncIds.add(aOv);
      }
      final tOv = r.t.toAccountSyncIdOverride;
      if (r.toAccount == null && tOv != null && tOv.isNotEmpty) {
        accSyncIds.add(tOv);
      }
    }
    if (catSyncIds.isEmpty && accSyncIds.isEmpty) return rows;

    // 2. Batch query SharedLedger* mirror tables
    final catBySyncId = <String, SharedLedgerCategory>{};
    if (catSyncIds.isNotEmpty) {
      final shared = await (db.select(db.sharedLedgerCategories)
            ..where((t) => t.syncId.isIn(catSyncIds.toList())))
          .get();
      for (final s in shared) {
        catBySyncId[s.syncId] = s;
      }
    }
    final accBySyncId = <String, SharedLedgerAccount>{};
    if (accSyncIds.isNotEmpty) {
      final shared = await (db.select(db.sharedLedgerAccounts)
            ..where((t) => t.syncId.isIn(accSyncIds.toList())))
          .get();
      for (final s in shared) {
        accBySyncId[s.syncId] = s;
      }
    }

    // 3. Backfill into each row
    return rows.map((r) {
      Category? category = r.category;
      Account? account = r.account;
      Account? toAccount = r.toAccount;

      final cOv = r.t.categorySyncIdOverride;
      if (category == null && cOv != null && cOv.isNotEmpty) {
        final s = catBySyncId[cOv];
        if (s != null) category = _syntheticCategoryFromShared(s);
      }
      final aOv = r.t.accountSyncIdOverride;
      if (account == null && aOv != null && aOv.isNotEmpty) {
        final s = accBySyncId[aOv];
        if (s != null) account = _syntheticAccountFromShared(s);
      }
      final tOv = r.t.toAccountSyncIdOverride;
      if (toAccount == null && tOv != null && tOv.isNotEmpty) {
        final s = accBySyncId[tOv];
        if (s != null) toAccount = _syntheticAccountFromShared(s);
      }

      return (
        t: r.t,
        category: category,
        account: account,
        toAccount: toAccount,
      );
    }).toList();
  }

  /// SharedLedgerCategory → synthetic Category. Use syntheticIdForSyncId instead of
  /// -1 — otherwise all shared categories get the same id, and clicking category details on the home page cannot look up
  /// the target syncId, showing 0 transactions in details page. Changed to hash derivation to align with picker / watchCategory paths.
  Category _syntheticCategoryFromShared(SharedLedgerCategory s) {
    return Category(
      id: syntheticIdForSyncId(s.syncId),
      name: s.name,
      kind: s.kind,
      icon: s.icon,
      sortOrder: s.sortOrder,
      parentId: (s.parentSyncId != null && s.parentSyncId!.isNotEmpty)
          ? syntheticIdForSyncId(s.parentSyncId!)
          : null,
      level: s.level,
      iconType: s.iconType,
      customIconPath: s.iconType == 'custom' && s.iconCloudSha256 != null
          ? 'custom_icons/shared_${s.iconCloudSha256}.png'
          : null,
      communityIconId: null,
      syncId: s.syncId,
    );
  }

  /// SharedLedgerAccount → synthetic Account. Same mapping as accountForTxProvider.
  Account _syntheticAccountFromShared(SharedLedgerAccount s) {
    return Account(
      id: syntheticIdForSyncId(s.syncId),
      ledgerId: 0,
      name: s.name,
      type: s.accountType,
      currency: s.currency,
      initialBalance: s.initialBalance ?? 0.0,
      createdAt: null,
      updatedAt: null,
      sortOrder: 0,
      creditLimit: s.creditLimit,
      billingDay: s.billingDay,
      paymentDueDay: s.paymentDueDay,
      bankName: s.bankName,
      cardLastFour: s.cardLastFour,
      note: s.note,
      syncId: s.syncId,
      // SharedLedgerAccounts mirror table has no hidden concept (hidden is the Owner's personal status,
      // not synced with shared ledger mirror), synthetic accounts are fixed as "not hidden".
      hidden: false,
    );
  }

  @override
  Stream<
      List<
          ({
            Transaction t,
            Category? category,
            Account? account,
            Account? toAccount
          })>> watchTransactionsWithCategoryInMonth({
    required int ledgerId,
    required DateTime month,
  }) {
    return Stream.fromFuture(_monthStartDayOf(ledgerId)).asyncExpand((sd) {
      final range = periodForLabel(month.year, month.month, sd);
      final q = (db.select(db.transactions)
            ..where((t) =>
                t.ledgerId.equals(ledgerId) &
                t.happenedAt.isBiggerOrEqualValue(range.start) &
                t.happenedAt.isSmallerThanValue(range.end))
            ..orderBy([
              (t) => d.OrderingTerm(
                  expression: t.happenedAt, mode: d.OrderingMode.desc)
            ]))
          .join(_txJoins());
      return _watchTxJoinWithSharedHydration(q);
    });
  }

  @override
  Stream<
      List<
          ({
            Transaction t,
            Category? category,
            Account? account,
            Account? toAccount
          })>> watchTransactionsWithCategoryInYear({
    required int ledgerId,
    required int year,
  }) {
    final start = DateTime(year, 1, 1);
    final end = DateTime(year + 1, 1, 1);
    final q = (db.select(db.transactions)
          ..where((t) =>
              t.ledgerId.equals(ledgerId) &
              t.happenedAt.isBiggerOrEqualValue(start) &
              t.happenedAt.isSmallerThanValue(end))
          ..orderBy([
            (t) => d.OrderingTerm(
                expression: t.happenedAt, mode: d.OrderingMode.desc)
          ]))
        .join(_txJoins());
    return _watchTxJoinWithSharedHydration(q);
  }

  @override
  Stream<
      List<
          ({
            Transaction t,
            Category? category,
            Account? account,
            Account? toAccount
          })>> watchTransactionsForCategoryInRange({
    required int ledgerId,
    required DateTime start,
    required DateTime end,
    int? categoryId,
    required String type,
  }) {
    final base = (db.select(db.transactions)
          ..where((t) =>
              t.ledgerId.equals(ledgerId) &
              t.type.equals(type) &
              t.happenedAt.isBiggerOrEqualValue(start) &
              t.happenedAt.isSmallerThanValue(end))
          ..orderBy([
            (t) => d.OrderingTerm(
                expression: t.happenedAt, mode: d.OrderingMode.desc)
          ]))
        .join(_txJoins());
    if (categoryId == null) {
      base.where(db.transactions.categoryId.isNull());
    } else {
      base.where(db.transactions.categoryId.equals(categoryId));
    }
    return _watchTxJoinWithSharedHydration(base);
  }

  static const _uuid = Uuid();

  @override
  Future<int> addTransaction({
    required int ledgerId,
    required String type,
    required double amount,
    int? categoryId,
    int? accountId,
    int? toAccountId,
    required DateTime happenedAt,
    String? note,
    String? syncId,
    String? categorySyncIdOverride,
    String? accountSyncIdOverride,
    String? toAccountSyncIdOverride,
    bool excludeFromStats = false,
    bool excludeFromBudget = false,
    int? recurringId,
    String? currencyCode,
    double? nativeAmount,
  }) async {
    // v30: Sub-repo receives "valued" direct write; fallbacks with conversion (lookup account/exchange rate) are in the aggregate
    // LocalRepository wrapper layer (sub-repo cannot get exchange rates).
    return db.into(db.transactions).insert(TransactionsCompanion.insert(
          ledgerId: ledgerId,
          type: type,
          amount: amount,
          categoryId: d.Value(categoryId),
          accountId: d.Value(accountId),
          toAccountId: d.Value(toAccountId),
          happenedAt: d.Value(happenedAt),
          note: d.Value(note),
          recurringId: d.Value(recurringId),
          syncId: d.Value(syncId ?? _uuid.v4()),
          categorySyncIdOverride: d.Value(categorySyncIdOverride),
          accountSyncIdOverride: d.Value(accountSyncIdOverride),
          toAccountSyncIdOverride: d.Value(toAccountSyncIdOverride),
          excludeFromStats: d.Value(excludeFromStats),
          excludeFromBudget: d.Value(excludeFromBudget),
          currencyCode: d.Value(currencyCode),
          nativeAmount: d.Value(nativeAmount),
        ));
  }

  @override
  Future<int> insertTransactionsBatch(
    List<TransactionsCompanion> items, {
    bool recordChanges = true,
  }) async {
    // Sub-repo does not attach changeTracker, recordChanges parameter has no effect on it — the real recording
    // is at the LocalRepository wrapper layer. Kept here only for interface consistency.
    if (items.isEmpty) return 0;
    final effectiveItems = items.map((item) {
      if (item.syncId == const d.Value.absent() || item.syncId.value == null) {
        return item.copyWith(syncId: d.Value(_uuid.v4()));
      }
      return item;
    }).toList();
    return db.transaction(() async {
      await db.batch((b) => b.insertAll(db.transactions, effectiveItems));
      return effectiveItems.length;
    });
  }

  @override
  Future<List<int>> insertTransactionsBatchWithRelations({
    required List<TransactionsCompanion> transactions,
    Map<int, List<int>> tagIdsByIndex = const {},
    Map<int, List<BatchAttachmentData>> attachmentsByIndex = const {},
    bool recordChanges = true,
  }) async {
    if (transactions.isEmpty) return const [];
    // Pre-fill syncId — batch insertAll does not return row id, must rely on syncId back-lookup.
    final effective = transactions.map((tx) {
      if (tx.syncId == const d.Value.absent() || tx.syncId.value == null) {
        return tx.copyWith(syncId: d.Value(_uuid.v4()));
      }
      return tx;
    }).toList();

    return db.transaction(() async {
      // 1. One-time batch insert all txs
      await db.batch((b) => b.insertAll(db.transactions, effective));

      // 2. SELECT back (id, syncId) mapping, aligned by effective order
      final syncIds = effective.map((c) => c.syncId.value!).toList();
      final inserted = await (db.select(db.transactions)
            ..where((t) => t.syncId.isIn(syncIds)))
          .get();
      final idBySyncId = <String, int>{
        for (final tx in inserted)
          if (tx.syncId != null) tx.syncId!: tx.id,
      };
      final ids = syncIds.map((s) => idBySyncId[s]!).toList();

      // 3. batch insert tag relations — caller must ensure tagIds are deduplicated, this method does not check duplicates
      //   (TransactionTags table has no UNIQUE constraint, select duplicate prevention is the source of N+1)
      if (tagIdsByIndex.isNotEmpty) {
        await db.batch((b) {
          for (final entry in tagIdsByIndex.entries) {
            final txId = ids[entry.key];
            for (final tagId in entry.value) {
              b.insert(
                db.transactionTags,
                TransactionTagsCompanion.insert(
                  transactionId: txId,
                  tagId: tagId,
                ),
              );
            }
          }
        });
      }

      // 4. batch insert attachment 元数据(文件本身在另一个流程下载)
      if (attachmentsByIndex.isNotEmpty) {
        await db.batch((b) {
          for (final entry in attachmentsByIndex.entries) {
            final txId = ids[entry.key];
            for (final att in entry.value) {
              b.insert(
                db.transactionAttachments,
                TransactionAttachmentsCompanion.insert(
                  transactionId: txId,
                  fileName: att.fileName,
                  originalName: d.Value(att.originalName),
                  fileSize: d.Value(att.fileSize),
                  width: d.Value(att.width),
                  height: d.Value(att.height),
                  sortOrder: d.Value(att.sortOrder),
                  cloudFileId: d.Value(att.cloudFileId),
                  cloudSha256: d.Value(att.cloudSha256),
                ),
              );
            }
          }
        });
      }

      return ids;
    });
  }

  @override
  Future<void> updateTransaction({
    required int id,
    required String type,
    required double amount,
    int? categoryId,
    String? note,
    DateTime? happenedAt,
    dynamic accountId,
    String? categorySyncIdOverride,
    String? accountSyncIdOverride,
    String? toAccountSyncIdOverride,
    bool? excludeFromStats,
    bool? excludeFromBudget,
    String? currencyCode,
    double? nativeAmount,
  }) async {
    // Handle accountId parameter
    final d.Value<int?> accountIdValue;
    if (accountId == null) {
      accountIdValue = const d.Value.absent();
    } else if (accountId is d.Value<int?>) {
      accountIdValue = accountId;
    } else {
      accountIdValue = d.Value(accountId as int?);
    }

    await (db.update(db.transactions)..where((t) => t.id.equals(id))).write(
      TransactionsCompanion(
        type: d.Value(type),
        amount: d.Value(amount),
        categoryId: d.Value(categoryId),
        note: d.Value(note),
        happenedAt:
            happenedAt != null ? d.Value(happenedAt) : const d.Value.absent(),
        accountId: accountIdValue,
        categorySyncIdOverride: d.Value(categorySyncIdOverride),
        accountSyncIdOverride: d.Value(accountSyncIdOverride),
        toAccountSyncIdOverride: d.Value(toAccountSyncIdOverride),
        // null = do not update (keep original value); non-null = explicit write
        excludeFromStats: excludeFromStats == null
            ? const d.Value.absent()
            : d.Value(excludeFromStats),
        excludeFromBudget: excludeFromBudget == null
            ? const d.Value.absent()
            : d.Value(excludeFromBudget),
        // v30: null = do not update (keep original snapshot); non-null = explicit write
        currencyCode: currencyCode == null
            ? const d.Value.absent()
            : d.Value(currencyCode),
        nativeAmount: nativeAmount == null
            ? const d.Value.absent()
            : d.Value(nativeAmount),
      ),
    );
  }

  /// Shared ledger: locally mark the creator / editor of a tx, allowing the UI to display avatars immediately.
  /// Server push.py already falls back to injecting userId, but local write paths (addTransaction /
  /// updateTransaction) do not know who the currentUser is, requiring the UI layer to call this
  /// method after writing.
  ///   - isCreate=true: writes both createdByUserId + lastEditedByUserId (new creation scenario)
  ///   - isCreate=false: writes only lastEditedByUserId (editing scenario, createdByUserId
  ///     maintains first-write-wins)
  Future<void> markTxAuthor({
    required int txId,
    required String userId,
    required bool isCreate,
  }) async {
    await (db.update(db.transactions)..where((t) => t.id.equals(txId))).write(
      TransactionsCompanion(
        createdByUserId: isCreate ? d.Value(userId) : const d.Value.absent(),
        lastEditedByUserId: d.Value(userId),
      ),
    );
  }

  @override
  Future<void> deleteTransaction(int id) async {
    // First delete associated tags
    await (db.delete(db.transactionTags)
          ..where((tt) => tt.transactionId.equals(id)))
        .go();

    // Then delete associated attachments
    await _deleteAttachmentsForTransaction(id);

    // Finally delete the transaction record
    await (db.delete(db.transactions)..where((t) => t.id.equals(id))).go();
  }

  /// Delete all attachments associated with a transaction (including files and database records)
  Future<void> _deleteAttachmentsForTransaction(int transactionId) async {
    try {
      // Get all attachments for this transaction
      final attachments = await (db.select(db.transactionAttachments)
            ..where((a) => a.transactionId.equals(transactionId)))
          .get();

      if (attachments.isEmpty) return;

      // Get attachment storage directory
      final appDir = await getApplicationDocumentsDirectory();
      final attachmentDir = Directory('${appDir.path}/attachments');
      final cacheDir = await getTemporaryDirectory();
      final thumbDir = Directory('${cacheDir.path}/attachment_thumbs');

      final fileNames = attachments.map((a) => a.fileName).toSet();

      // Delete database records first, then delete physical files by reference count: when multiple entries share the same file, only when no
      // other rows reference this fileName is the physical file deleted, avoiding accidental deletion of images still used by other entries.
      await (db.delete(db.transactionAttachments)
            ..where((a) => a.transactionId.equals(transactionId)))
          .go();

      for (final fileName in fileNames) {
        final stillRef = await (db.select(db.transactionAttachments)
              ..where((a) => a.fileName.equals(fileName)))
            .getSingleOrNull();
        if (stillRef != null) continue; // Still referenced by other rows, keep physical file

        final file = File('${attachmentDir.path}/$fileName');
        if (await file.exists()) {
          await file.delete();
          logger.debug('LocalTransactionRepository', 'Deleted attachment file: $fileName');
        }
        final thumbName =
            '${path.basenameWithoutExtension(fileName)}_thumb.jpg';
        final thumbFile = File('${thumbDir.path}/$thumbName');
        if (await thumbFile.exists()) {
          await thumbFile.delete();
        }
      }

      logger.info('LocalTransactionRepository',
          'Deleted ${attachments.length} attachments for transaction $transactionId');
    } catch (e, stackTrace) {
      logger.error('LocalTransactionRepository', 'Failed to delete transaction attachments', e, stackTrace);
      // Do not throw exception, continue deleting transaction
    }
  }

  @override
  Future<Transaction?> getTransactionById(int id) async {
    return await (db.select(db.transactions)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
  }

  @override
  Future<int> insertTransactionCompanion(
    TransactionsCompanion item, {
    bool recordChanges = true,
  }) async {
    // Sub-repo does not attach changeTracker, recordChanges kept only for interface consistency.
    final effective =
        item.syncId == const d.Value.absent() || item.syncId.value == null
            ? item.copyWith(syncId: d.Value(_uuid.v4()))
            : item;
    return await db.into(db.transactions).insert(effective);
  }

  @override
  Stream<
      List<
          ({
            Transaction t,
            Category? category,
            Account? account,
            Account? toAccount
          })>> transactionsWithCategoryAll({
    int? ledgerId,
  }) =>
      watchTransactionsWithCategoryAll(ledgerId: ledgerId);

  @override
  Future<
      List<
          ({
            Transaction t,
            Category? category,
            Account? account,
            Account? toAccount
          })>> getRecentTransactionsWithCategory({
    required int ledgerId,
    required int limit,
  }) async {
    final q = (db.select(db.transactions)
          ..where((t) => t.ledgerId.equals(ledgerId))
          ..orderBy([
            (t) => d.OrderingTerm(
                expression: t.happenedAt, mode: d.OrderingMode.desc)
          ])
          ..limit(limit))
        .join(_txJoins());
    return _getTxJoinWithSharedHydration(q);
  }

  d.Expression<bool> _ledgerDateFilter(
    $TransactionsTable table,
    int ledgerId,
    TransactionDateRange? range,
  ) {
    final ledger = table.ledgerId.equals(ledgerId);
    if (range == null) return ledger;
    return ledger &
        table.happenedAt.isBiggerOrEqualValue(range.start) &
        table.happenedAt.isSmallerThanValue(range.endExclusive);
  }

  @override
  Stream<int> watchTransactionCount({
    required int ledgerId,
    TransactionDateRange? range,
  }) {
    final transactions = db.transactions;
    final count = transactions.id.count();
    final query = db.selectOnly(transactions)
      ..addColumns([count])
      ..where(_ledgerDateFilter(transactions, ledgerId, range));
    return query.watchSingle().map((row) => row.read(count) ?? 0).distinct();
  }

  @override
  Future<
      List<
          ({
            Transaction t,
            Category? category,
            Account? account,
            Account? toAccount
          })>> getTransactionsWithCategoryInRange({
    required int ledgerId,
    required DateTime start,
    required DateTime end,
  }) {
    final q = (db.select(db.transactions)
          ..where((t) =>
              _ledgerDateFilter(t, ledgerId, (start: start, endExclusive: end)))
          ..orderBy([
            (t) => d.OrderingTerm(
                  expression: t.happenedAt,
                  mode: d.OrderingMode.desc,
                ),
          ]))
        .join(_txJoins());
    return _getTxJoinWithSharedHydration(q);
  }

  @override
  Future<
      List<
          ({
            Transaction t,
            Category? category,
            Account? account,
            Account? toAccount
          })>> getTransactionsWithCategoryByIds({
    required int ledgerId,
    required List<int> transactionIds,
  }) {
    if (transactionIds.isEmpty) return Future.value(const []);
    final q = (db.select(db.transactions)
          ..where(
              (t) => t.ledgerId.equals(ledgerId) & t.id.isIn(transactionIds))
          ..orderBy([
            (t) => d.OrderingTerm(
                  expression: t.happenedAt,
                  mode: d.OrderingMode.desc,
                ),
          ]))
        .join(_txJoins());
    return _getTxJoinWithSharedHydration(q);
  }

  Future<
      List<
          ({
            Transaction t,
            Category? category,
            Account? account,
            Account? toAccount
          })>> _getTxJoinWithSharedHydration(d.JoinedSelectStatement q) async {
    final rows = await q.get();
    final out = rows
        .map((r) => (
              t: r.readTable(db.transactions),
              category: r.readTableOrNull(db.categories),
              account: r.readTableOrNull(_fromAccountTable),
              toAccount: r.readTableOrNull(_toAccountTable),
            ))
        .toList();
    return _hydrateSharedOverrides(out);
  }

  @override
  Future<List<NoteHistoryEntry>> getNoteHistory({
    required int ledgerId,
    int? categoryId,
    String? categorySyncId,
    required NoteHistorySort sort,
    int limit = 20,
  }) async {
    // Note history is directly aggregated based on saved transactions, avoiding maintaining cache copies that would fall out of sync with sync data.
    final effectiveLimit = limit.clamp(1, 100).toInt();
    final whereClauses = <String>[
      'ledger_id = ?',
      'note IS NOT NULL',
      "TRIM(note) <> ''",
    ];
    final variables = <d.Variable>[d.Variable.withInt(ledgerId)];

    // Shared ledger Owner categories are stored with syncId override, prioritize filtering using it.
    if (categorySyncId != null && categorySyncId.isNotEmpty) {
      whereClauses.add('category_sync_id_override = ?');
      variables.add(d.Variable.withString(categorySyncId));
    } else if (categoryId != null) {
      whereClauses.add('category_id = ?');
      variables.add(d.Variable.withInt(categoryId));
    }

    final orderBy = sort == NoteHistorySort.frequency
        ? 'usage_count DESC, last_used_at DESC, normalized_note ASC'
        : 'last_used_at DESC, usage_count DESC, normalized_note ASC';
    variables.add(d.Variable.withInt(effectiveLimit));

    final rows = await db
        .customSelect(
          '''
      SELECT
        TRIM(note) AS normalized_note,
        COUNT(*) AS usage_count,
        MAX(happened_at) AS last_used_at
      FROM transactions
      WHERE ${whereClauses.join(' AND ')}
      GROUP BY TRIM(note)
      ORDER BY $orderBy
      LIMIT ?
      ''',
          variables: variables,
          readsFrom: {db.transactions},
        )
        .get();

    return rows.map((row) {
      // Aggregate columns come from SQLite, unified conversion ensures consistent return types across Android, iOS and desktop.
      final usageCount = row.data['usage_count'];
      final count = usageCount is BigInt
          ? usageCount.toInt()
          : usageCount is num
              ? usageCount.toInt()
              : 0;
      return NoteHistoryEntry(
        note: row.read<String>('normalized_note'),
        usageCount: count,
      );
    }).toList();
  }

  @override
  Future<int> countByTypeInRange({
    required int ledgerId,
    required String type,
    required DateTime start,
    required DateTime end,
  }) async {
    final row = await db.customSelect(
      'SELECT COUNT(*) AS c FROM transactions WHERE ledger_id = ?1 AND type = ?2 AND happened_at >= ?3 AND happened_at < ?4',
      variables: [
        d.Variable<int>(ledgerId),
        d.Variable<String>(type),
        d.Variable<DateTime>(start),
        d.Variable<DateTime>(end),
      ],
      readsFrom: {db.transactions},
    ).getSingle();
    final v = row.data['c'];
    if (v is int) return v;
    if (v is BigInt) return v.toInt();
    if (v is num) return v.toInt();
    return 0;
  }

  @override
  Future<List<Transaction>> getTransactionsByLedger(int ledgerId) async {
    return await (db.select(db.transactions)
          ..where((t) => t.ledgerId.equals(ledgerId))
          ..orderBy([
            (t) => d.OrderingTerm(
                expression: t.happenedAt, mode: d.OrderingMode.desc)
          ]))
        .get();
  }

  @override
  Future<List<Transaction>> getTransactionsByLedgerInRange({
    required int ledgerId,
    required DateTime start,
    required DateTime end,
  }) async {
    return await (db.select(db.transactions)
          ..where((t) =>
              t.ledgerId.equals(ledgerId) &
              t.happenedAt.isBiggerOrEqualValue(start) &
              t.happenedAt.isSmallerThanValue(end))
          ..orderBy([
            (t) => d.OrderingTerm(
                expression: t.happenedAt, mode: d.OrderingMode.desc)
          ]))
        .get();
  }

  @override
  Future<List<Transaction>> getRecentTransactions(
    int ledgerId, {
    int limit = 10,
  }) async {
    return await (db.select(db.transactions)
          ..where((t) => t.ledgerId.equals(ledgerId))
          ..orderBy([
            (t) => d.OrderingTerm(
                expression: t.happenedAt, mode: d.OrderingMode.desc)
          ])
          ..limit(limit))
        .get();
  }

  @override
  Future<void> updateTransactionFields({
    required int id,
    dynamic accountId,
    dynamic toAccountId,
    String? accountSyncIdOverride,
    String? toAccountSyncIdOverride,
    bool writeAccountSyncIdOverride = false,
    bool writeToAccountSyncIdOverride = false,
    int? categoryId,
    String? categorySyncIdOverride,
    bool writeCategory = false,
    String? note,
    bool writeNote = false,
  }) async {
    // accountId / toAccountId accept three semantics: null (absent / do not update), int (direct write),
    // `d.Value<int?>` (explicit null clearing), aligned with updateTransaction.
    final d.Value<int?> accountIdValue;
    if (accountId == null) {
      accountIdValue = const d.Value.absent();
    } else if (accountId is d.Value<int?>) {
      accountIdValue = accountId;
    } else {
      accountIdValue = d.Value(accountId as int?);
    }
    final d.Value<int?> toAccountIdValue;
    if (toAccountId == null) {
      toAccountIdValue = const d.Value.absent();
    } else if (toAccountId is d.Value<int?>) {
      toAccountIdValue = toAccountId;
    } else {
      toAccountIdValue = d.Value(toAccountId as int?);
    }
    await (db.update(db.transactions)..where((t) => t.id.equals(id))).write(
      TransactionsCompanion(
        categoryId:
            writeCategory ? d.Value(categoryId) : const d.Value.absent(),
        categorySyncIdOverride: writeCategory
            ? d.Value(categorySyncIdOverride)
            : const d.Value.absent(),
        note: writeNote ? d.Value(note) : const d.Value.absent(),
        accountId: accountIdValue,
        toAccountId: toAccountIdValue,
        // override writes only move when explicitly requested by caller (otherwise keep Drift old value),
        // distinct from dart null default behavior (=absent). Shared ledger Editor scenario:
        // synthetic account → accountId=null + write syncIdOverride here.
        accountSyncIdOverride: writeAccountSyncIdOverride
            ? d.Value(accountSyncIdOverride)
            : const d.Value.absent(),
        toAccountSyncIdOverride: writeToAccountSyncIdOverride
            ? d.Value(toAccountSyncIdOverride)
            : const d.Value.absent(),
      ),
    );
  }

  @override
  Future<Transaction?> getFirstTransactionByLedger(int ledgerId) async {
    return await (db.select(db.transactions)
          ..where((t) => t.ledgerId.equals(ledgerId))
          ..orderBy([
            (t) => d.OrderingTerm(
                expression: t.happenedAt, mode: d.OrderingMode.asc)
          ])
          ..limit(1))
        .getSingleOrNull();
  }

  @override
  Future<Transaction?> getLastTransactionByLedger(int ledgerId) async {
    return await (db.select(db.transactions)
          ..where((t) => t.ledgerId.equals(ledgerId))
          ..orderBy([
            (t) => d.OrderingTerm(
                expression: t.happenedAt, mode: d.OrderingMode.desc)
          ])
          ..limit(1))
        .getSingleOrNull();
  }

  @override
  Future<DateTime?> getEarliestTransactionDate() async {
    // Exclude shared ledgers joined as members (is_shared=1 and my_role!='owner') — same caliber as asset stats /
    // getAccountDailyBalances (#333), otherwise the starting point of trend "All" will be pulled forward by
    // early transactions of other people's ledgers. Shared ledgers owned by oneself are not excluded.
    final sharedRows = await (db.selectOnly(db.ledgers)
          ..addColumns([db.ledgers.id])
          ..where(db.ledgers.isShared.equals(true) &
              db.ledgers.myRole.equals('owner').not()))
        .get();
    final sharedIds = sharedRows.map((r) => r.read(db.ledgers.id)!).toList();
    final row = await (db.select(db.transactions)
          ..where((t) => t.ledgerId.isNotIn(sharedIds))
          ..orderBy([
            (t) => d.OrderingTerm(
                expression: t.happenedAt, mode: d.OrderingMode.asc)
          ])
          ..limit(1))
        .getSingleOrNull();
    return row?.happenedAt;
  }

  // ==================== Calendar functionality ====================

  @override
  Future<Map<String, (double, double)>> getDailyTotalsByMonth({
    required int ledgerId,
    required DateTime month,
  }) async {
    final startDate = DateTime(month.year, month.month, 1);
    final endDate = DateTime(month.year, month.month + 1, 0, 23, 59, 59);

    // SQL aggregation query
    // Drift stores DateTime as Unix timestamp (seconds), directly use strftime
    final query = '''
      SELECT
        strftime('%Y-%m-%d', happened_at, 'unixepoch', 'localtime') as date,
        SUM(CASE WHEN type = 'income' AND exclude_from_stats = 0 THEN COALESCE(native_amount, amount) ELSE 0 END) as income,
        SUM(CASE WHEN type = 'expense' AND exclude_from_stats = 0 THEN COALESCE(native_amount, amount) ELSE 0 END) as expense
      FROM transactions
      WHERE ledger_id = ?
        AND happened_at >= ?
        AND happened_at <= ?
      GROUP BY date
      ORDER BY date DESC
    ''';

    final results = await db.customSelect(
      query,
      variables: [
        d.Variable.withInt(ledgerId),
        d.Variable.withDateTime(startDate),
        d.Variable.withDateTime(endDate),
      ],
    ).get();

    final map = <String, (double, double)>{};
    for (final row in results) {
      final date = row.read<String?>('date');
      if (date == null) continue; // Skip null date
      final income = row.read<double>('income');
      final expense = row.read<double>('expense');
      map[date] = (income, expense);
    }

    return map;
  }

  @override
  Future<
      List<
          ({
            Transaction t,
            Category? category,
            List<Tag> tags,
            List<TransactionAttachment> attachments,
            Account? account,
          })>> getTransactionsByDate({
    required int ledgerId,
    required DateTime date,
  }) async {
    final startOfDay = DateTime(date.year, date.month, date.day);
    final endOfDay = DateTime(date.year, date.month, date.day, 23, 59, 59);

    // Query all transactions for the day
    final transactions = await (db.select(db.transactions)
          ..where((t) =>
              t.ledgerId.equals(ledgerId) &
              t.happenedAt.isBetweenValues(startOfDay, endOfDay))
          ..orderBy([
            (t) => d.OrderingTerm(
                expression: t.happenedAt, mode: d.OrderingMode.desc)
          ]))
        .get();

    if (transactions.isEmpty) {
      return [];
    }

    final txIds = transactions.map((t) => t.id).toList();

    // Batch query categories
    final categoriesMap = <int, Category>{};
    for (final tx in transactions) {
      if (tx.categoryId != null) {
        final category = await (db.select(db.categories)
              ..where((c) => c.id.equals(tx.categoryId!)))
            .getSingleOrNull();
        if (category != null) {
          categoriesMap[tx.categoryId!] = category;
        }
      }
    }

    // Batch query tags
    final tagsMap = <int, List<Tag>>{};
    final tagRelations = await (db.select(db.transactionTags)
          ..where((tt) => tt.transactionId.isIn(txIds)))
        .get();

    final tagIds = tagRelations.map((r) => r.tagId).toSet();
    if (tagIds.isNotEmpty) {
      final tags = await (db.select(db.tags)
            ..where((t) => t.id.isIn(tagIds.toList())))
          .get();
      final tagsById = {for (var tag in tags) tag.id: tag};

      for (final rel in tagRelations) {
        final tag = tagsById[rel.tagId];
        if (tag != null) {
          tagsMap.putIfAbsent(rel.transactionId, () => []).add(tag);
        }
      }
    }

    // Batch query attachments
    final attachmentsMap = <int, List<TransactionAttachment>>{};
    final attachments = await (db.select(db.transactionAttachments)
          ..where((a) => a.transactionId.isIn(txIds)))
        .get();
    for (final attachment in attachments) {
      attachmentsMap
          .putIfAbsent(attachment.transactionId, () => [])
          .add(attachment);
    }

    // Batch query accounts
    final accountIds = transactions
        .where((t) => t.accountId != null)
        .map((t) => t.accountId!)
        .toSet();
    final accountsMap = <int, Account>{};
    if (accountIds.isNotEmpty) {
      final accounts = await (db.select(db.accounts)
            ..where((a) => a.id.isIn(accountIds.toList())))
          .get();
      for (final account in accounts) {
        accountsMap[account.id] = account;
      }
    }

    // Assemble results
    final raw = transactions.map((tx) {
      return (
        t: tx,
        category: tx.categoryId != null ? categoriesMap[tx.categoryId] : null,
        tags: tagsMap[tx.id] ?? [],
        attachments: attachmentsMap[tx.id] ?? [],
        account: tx.accountId != null ? accountsMap[tx.accountId] : null,
      );
    }).toList();
    return _hydrateSharedOverridesFull(raw);
  }

  /// §7 Shared ledger unified hydration:
  /// - tx.categoryId is null + categorySyncIdOverride is not null → query SharedLedgerCategories
  ///   construct synthetic Category (same as _hydrateSharedCategoryOverrides)
  /// - tx.accountId is null + accountSyncIdOverride is not null → query SharedLedgerAccounts
  ///   construct synthetic Account
  /// - tx.tagSyncIdsOverride is not null → query TransactionTagOverrides → SharedLedgerTags
  ///   union to tags list (synthetic id<0)
  ///
  /// Calendar page / details page and any other query returning a complete tuple of tx + category + tags + account
  /// use this helper as fallback, consistent with transaction_list going through _hydrateSharedCategoryOverrides.
  Future<
      List<
          ({
            Transaction t,
            Category? category,
            List<Tag> tags,
            List<TransactionAttachment> attachments,
            Account? account,
          })>> _hydrateSharedOverridesFull(
    List<
            ({
              Transaction t,
              Category? category,
              List<Tag> tags,
              List<TransactionAttachment> attachments,
              Account? account,
            })>
        rows,
  ) async {
    if (rows.isEmpty) return rows;

    // Collect syncId / tx.syncId that need hydration
    final catSyncIds = <String>{};
    final accSyncIds = <String>{};
    final txSyncIds = <String>{};
    for (final r in rows) {
      final cov = r.t.categorySyncIdOverride;
      if (r.category == null && cov != null && cov.isNotEmpty) {
        catSyncIds.add(cov);
      }
      final aov = r.t.accountSyncIdOverride;
      if (r.account == null && aov != null && aov.isNotEmpty) {
        accSyncIds.add(aov);
      }
      if (r.t.syncId != null && r.t.syncId!.isNotEmpty) {
        txSyncIds.add(r.t.syncId!);
      }
    }

    // Batch query shared categories
    final sharedCatBySyncId = <String, SharedLedgerCategory>{};
    if (catSyncIds.isNotEmpty) {
      final list = await (db.select(db.sharedLedgerCategories)
            ..where((t) => t.syncId.isIn(catSyncIds.toList())))
          .get();
      for (final s in list) {
        sharedCatBySyncId[s.syncId] = s;
      }
    }

    // Batch query shared accounts
    final sharedAccBySyncId = <String, SharedLedgerAccount>{};
    if (accSyncIds.isNotEmpty) {
      final list = await (db.select(db.sharedLedgerAccounts)
            ..where((t) => t.syncId.isIn(accSyncIds.toList())))
          .get();
      for (final s in list) {
        sharedAccBySyncId[s.syncId] = s;
      }
    }

    // Batch query tag overrides + shared tags
    final tagOverridesByTxSyncId = <String, List<String>>{};
    final sharedTagBySyncId = <String, SharedLedgerTag>{};
    if (txSyncIds.isNotEmpty) {
      final overrides = await (db.select(db.transactionTagOverrides)
            ..where((t) => t.transactionSyncId.isIn(txSyncIds.toList())))
          .get();
      for (final ov in overrides) {
        tagOverridesByTxSyncId
            .putIfAbsent(ov.transactionSyncId, () => [])
            .add(ov.tagSyncId);
      }
      if (overrides.isNotEmpty) {
        final tagSids = overrides.map((o) => o.tagSyncId).toSet().toList();
        final sharedTags = await (db.select(db.sharedLedgerTags)
              ..where((t) => t.syncId.isIn(tagSids)))
            .get();
        for (final s in sharedTags) {
          sharedTagBySyncId[s.syncId] = s;
        }
      }
    }

    return rows.map((r) {
      Category? category = r.category;
      Account? account = r.account;
      List<Tag> tags = r.tags;

      if (category == null) {
        final cov = r.t.categorySyncIdOverride;
        if (cov != null && cov.isNotEmpty) {
          final s = sharedCatBySyncId[cov];
          if (s != null) {
            category = Category(
              id: syntheticIdForSyncId(s.syncId),
              name: s.name,
              kind: s.kind,
              icon: s.icon,
              sortOrder: s.sortOrder,
              parentId: (s.parentSyncId != null && s.parentSyncId!.isNotEmpty)
          ? syntheticIdForSyncId(s.parentSyncId!)
          : null,
              level: s.level,
              iconType: s.iconType,
              customIconPath:
                  s.iconType == 'custom' && s.iconCloudSha256 != null
                      ? 'custom_icons/shared_${s.iconCloudSha256}.png'
                      : null,
              communityIconId: null,
              syncId: s.syncId,
            );
          }
        }
      }

      if (account == null) {
        final aov = r.t.accountSyncIdOverride;
        if (aov != null && aov.isNotEmpty) {
          final s = sharedAccBySyncId[aov];
          if (s != null) {
            account = Account(
              id: syntheticIdForSyncId(s.syncId),
              ledgerId: r.t.ledgerId,
              name: s.name,
              type: s.accountType,
              currency: s.currency,
              note: s.note,
              initialBalance: s.initialBalance ?? 0.0,
              sortOrder: 0,
              creditLimit: s.creditLimit,
              billingDay: s.billingDay,
              paymentDueDay: s.paymentDueDay,
              bankName: s.bankName,
              cardLastFour: s.cardLastFour,
              createdAt: DateTime.now(),
              updatedAt: DateTime.now(),
              syncId: s.syncId,
              // SharedLedgerAccounts mirror table has no hidden concept (hidden is the Owner's
              // personal status, not synced with shared ledger mirror), synthetic accounts are fixed as "not hidden".
              hidden: false,
            );
          }
        }
      }

      final txSid = r.t.syncId;
      if (txSid != null && tagOverridesByTxSyncId.containsKey(txSid)) {
        final extra = <Tag>[];
        for (final tagSid in tagOverridesByTxSyncId[txSid]!) {
          final s = sharedTagBySyncId[tagSid];
          if (s != null) {
            extra.add(Tag(
              id: syntheticIdForSyncId(s.syncId),
              name: s.name,
              color: s.color,
              sortOrder: 0,
              createdAt: DateTime.now(),
              syncId: s.syncId,
            ));
          }
        }
        if (extra.isNotEmpty) tags = [...tags, ...extra];
      }

      return (
        t: r.t,
        category: category,
        tags: tags,
        attachments: r.attachments,
        account: account,
      );
    }).toList();
  }

  @override
  Future<
      List<
          ({
            Transaction t,
            Category? category,
            List<Tag> tags,
            List<TransactionAttachment> attachments,
            Account? account,
          })>> getTransactionsByDateRange({
    required int ledgerId,
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    // Query all transactions within the time range
    final transactions = await (db.select(db.transactions)
          ..where((t) =>
              t.ledgerId.equals(ledgerId) &
              t.happenedAt.isBetweenValues(startDate, endDate))
          ..orderBy([
            (t) => d.OrderingTerm(
                  expression: t.happenedAt,
                  mode: d.OrderingMode.desc,
                ),
          ]))
        .get();

    // Batch get all related category, tags, attachments, account
    final result = <({
      Transaction t,
      Category? category,
      List<Tag> tags,
      List<TransactionAttachment> attachments,
      Account? account,
    })>[];

    for (final transaction in transactions) {
      // Get categories
      Category? category;
      if (transaction.categoryId != null) {
        category = await (db.select(db.categories)
              ..where((c) => c.id.equals(transaction.categoryId!)))
            .getSingleOrNull();
      }

      // Get tags
      final tagRelations = await (db.select(db.transactionTags)
            ..where((tt) => tt.transactionId.equals(transaction.id)))
          .get();

      final tags = <Tag>[];
      for (final rel in tagRelations) {
        final tag = await (db.select(db.tags)
              ..where((t) => t.id.equals(rel.tagId)))
            .getSingleOrNull();
        if (tag != null) tags.add(tag);
      }

      // Get attachments
      final attachments = await (db.select(db.transactionAttachments)
            ..where((a) => a.transactionId.equals(transaction.id)))
          .get();

      // Get accounts
      Account? account;
      if (transaction.accountId != null) {
        account = await (db.select(db.accounts)
              ..where((a) => a.id.equals(transaction.accountId!)))
            .getSingleOrNull();
      }

      result.add((
        t: transaction,
        category: category,
        tags: tags,
        attachments: attachments,
        account: account,
      ));
    }

    return _hydrateSharedOverridesFull(result);
  }

  @override
  Future<List<String>> getTransactionDatesByMonth({
    required int ledgerId,
    required DateTime month,
  }) async {
    final startDate = DateTime(month.year, month.month, 1);
    final endDate = DateTime(month.year, month.month + 1, 0, 23, 59, 59);

    final query = '''
      SELECT DISTINCT DATE(happened_at) as date
      FROM transactions
      WHERE ledger_id = ?
        AND happened_at >= ?
        AND happened_at <= ?
      ORDER BY date DESC
    ''';

    final results = await db.customSelect(
      query,
      variables: [
        d.Variable.withInt(ledgerId),
        d.Variable.withDateTime(startDate),
        d.Variable.withDateTime(endDate),
      ],
    ).get();

    return results
        .map((row) => row.read<String?>('date'))
        .where((date) => date != null)
        .cast<String>()
        .toList();
  }

  // ==================== syncId related ====================

  @override
  Future<Transaction?> getTransactionBySyncId(String syncId) async {
    return await (db.select(db.transactions)
          ..where((t) => t.syncId.equals(syncId)))
        .getSingleOrNull();
  }

  @override
  Future<void> updateTransactionBySyncId({
    required String syncId,
    required String type,
    required double amount,
    int? categoryId,
    int? accountId,
    int? toAccountId,
    required DateTime happenedAt,
    String? note,
  }) async {
    await (db.update(db.transactions)..where((t) => t.syncId.equals(syncId)))
        .write(TransactionsCompanion(
      type: d.Value(type),
      amount: d.Value(amount),
      categoryId: d.Value(categoryId),
      accountId: d.Value(accountId),
      toAccountId: d.Value(toAccountId),
      happenedAt: d.Value(happenedAt),
      note: d.Value(note),
    ));
  }

  @override
  Future<void> deleteTransactionBySyncId(String syncId) async {
    // First find transaction ID in order to delete related data
    final tx = await getTransactionBySyncId(syncId);
    if (tx != null) {
      await deleteTransaction(tx.id);
    }
  }

  @override
  Future<Map<String, int>> updateTransactionsBatchBySyncId(
    List<TransactionUpdateBySyncIdData> updates, {
    bool recordChanges = true,
  }) async {
    if (updates.isEmpty) return const {};
    return db.transaction(() async {
      await db.batch((b) {
        for (final u in updates) {
          b.update(
            db.transactions,
            TransactionsCompanion(
              type: d.Value(u.type),
              amount: d.Value(u.amount),
              categoryId: d.Value(u.categoryId),
              accountId: d.Value(u.accountId),
              toAccountId: d.Value(u.toAccountId),
              happenedAt: d.Value(u.happenedAt),
              note: d.Value(u.note),
            ),
            where: (t) => t.syncId.equals(u.syncId),
          );
        }
      });
      // Back-lookup (syncId, txId) mapping, caller uses it to batch update tag associations
      final syncIds = updates.map((u) => u.syncId).toList();
      final rows = await (db.select(db.transactions)
            ..where((t) => t.syncId.isIn(syncIds)))
          .get();
      return {
        for (final tx in rows)
          if (tx.syncId != null) tx.syncId!: tx.id,
      };
    });
  }

  @override
  Future<int> deleteTransactionsBatchBySyncIds(
    List<String> syncIds, {
    bool recordChanges = true,
  }) async {
    // recordChanges handled by LocalRepository wrapper (sub-repo has no changeTracker).
    if (syncIds.isEmpty) return 0;
    return db.transaction(() async {
      // First SELECT to get tx id list (used to delete transactionTags / attachments associations)
      final rows = await (db.select(db.transactions)
            ..where((t) => t.syncId.isIn(syncIds)))
          .get();
      final txIds = rows.map((r) => r.id).toList();
      if (txIds.isEmpty) return 0;
      // Delete related data (cascade)
      await (db.delete(db.transactionTags)
            ..where((t) => t.transactionId.isIn(txIds)))
          .go();
      await (db.delete(db.transactionAttachments)
            ..where((t) => t.transactionId.isIn(txIds)))
          .go();
      // Main table DELETE WHERE IN — delete N rows in one SQL
      final deleted = await (db.delete(db.transactions)
            ..where((t) => t.id.isIn(txIds)))
          .go();
      return deleted;
    });
  }
}

class _AllTransactionReadCancelled implements Exception {
  const _AllTransactionReadCancelled();
}

/// Per-active-scope replay with one read in flight. A plain broadcast stream
/// would strand a late `.first` listener. Each listener receives its own List,
/// while the immutable transaction/resource objects can safely be shared.
class _AllTransactionWatch {
  _AllTransactionWatch(this.db, this.read, this.onUnused);

  final BeeDatabase db;
  final Future<List<_TransactionRow>> Function(bool Function()) read;
  final void Function(_AllTransactionWatch) onUnused;
  final _listeners = <MultiStreamController<List<_TransactionRow>>>{};
  StreamSubscription? _updates;
  List<_TransactionRow>? _last;
  bool _running = false, _dirty = false, _disposed = false;
  int _revision = 0;

  void attach(MultiStreamController<List<_TransactionRow>> listener) {
    _listeners.add(listener);
    listener.onCancel = () {
      _listeners.remove(listener);
      if (_listeners.isEmpty) _dispose();
    };
    if (_updates == null) {
      // Create the update stream outside the read transaction. Drift closes
      // streams created in a transaction when that transaction ends.
      _updates = db
          .tableUpdates(d.TableUpdateQuery.onAllTables({
            db.transactions,
            db.categories,
            db.accounts,
            db.sharedLedgerCategories,
            db.sharedLedgerAccounts,
          }))
          .listen((_) => _invalidate(), onError: _error, onDone: _dispose);
      _invalidate();
    } else if (_last != null) {
      // tableUpdates intentionally dispatches asynchronously. Let already
      // queued commit notifications invalidate the cache before late replay.
      final revision = _revision;
      unawaited(Future<void>(() {
        if (!_disposed &&
            _listeners.contains(listener) &&
            revision == _revision &&
            _last != null) {
          listener.add(List.of(_last!));
        }
      }));
    } else if (!_running) {
      _invalidate();
    }
  }

  void _invalidate() {
    if (_disposed) return;
    _revision++;
    _last = null;
    _dirty = true;
    if (!_running) unawaited(_pump());
  }

  Future<void> _pump() async {
    _running = true;
    try {
      while (!_disposed && _dirty) {
        _dirty = false;
        final revision = _revision;
        try {
          final rows = await read(() => !_disposed);
          if (_disposed) return;
          if (revision != _revision) continue;
          _last = rows;
          for (final listener in List.of(_listeners)) {
            listener.add(List.of(rows));
          }
        } catch (error, stack) {
          if (_disposed) return;
          if (revision == _revision) _error(error, stack);
        }
      }
    } finally {
      _running = false;
    }
  }

  void _error(Object error, StackTrace stack) {
    if (_disposed) return;
    for (final listener in List.of(_listeners)) {
      listener.addError(error, stack);
    }
  }

  void _dispose() {
    if (_disposed) return;
    _disposed = true;
    _last = null;
    final updates = _updates;
    if (updates != null) unawaited(updates.cancel());
    for (final listener in List.of(_listeners)) {
      listener.close();
    }
    _listeners.clear();
    onUnused(this);
  }
}

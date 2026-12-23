import 'package:drift/drift.dart' as d;
import '../data/db.dart';
import '../data/repositories/base_repository.dart';
import '../data/repositories/transaction_repository.dart' show BatchAttachmentData;
import 'currency/rate_math.dart';
import 'system/logger_service.dart';

/// Unified data import service
///
/// Used for CSV import and cloud restore, ensuring both use identical import logic

// --- Import Data Models ---

/// Import account data
class ImportAccount {
  final String name;
  final String? type;
  final String? currency;
  final double? initialBalance;

  const ImportAccount({
    required this.name,
    this.type,
    this.currency,
    this.initialBalance,
  });
}

/// Import category data
class ImportCategory {
  final String name;
  final String kind; // 'income' or 'expense'
  final int level; // 1 or 2
  final int sortOrder; // Sort order
  final String? icon;
  final String? parentName; // Parent category name for subcategories
  final String? iconType; // Icon type: material / custom / community
  final String? customIconPath; // Custom icon path
  final String? communityIconId; // Community icon ID

  const ImportCategory({
    required this.name,
    required this.kind,
    this.level = 1,
    this.sortOrder = 0,
    this.icon,
    this.parentName,
    this.iconType,
    this.customIconPath,
    this.communityIconId,
  });
}

/// Import tag data
class ImportTag {
  final String name;
  final String? color;

  const ImportTag({
    required this.name,
    this.color,
  });
}

/// Import attachment data
class ImportAttachment {
  final String fileName;
  final String? originalName;
  final int? fileSize;
  final int? width;
  final int? height;
  final int sortOrder;
  final String? cloudFileId;
  final String? cloudSha256;

  const ImportAttachment({
    required this.fileName,
    this.originalName,
    this.fileSize,
    this.width,
    this.height,
    this.sortOrder = 0,
    this.cloudFileId,
    this.cloudSha256,
  });
}

/// Import transaction data
class ImportTransaction {
  final String type; // 'income', 'expense', 'transfer'
  final double amount;
  final String? categoryName;
  final String? categoryKind;
  final DateTime happenedAt;
  final String? note;
  final String? accountName; // Regular account (income/expense)
  final String? fromAccountName; // Source account (transfer)
  final String? toAccountName; // Target account (transfer)
  final List<String>? tagNames; // List of tag names
  final int? categoryId; // Pre-resolved category ID (takes precedence over categoryName)
  final List<ImportAttachment>? attachments; // List of attachment metadata
  final String? syncId; // Unique identifier for cross-device sync
  /// v30 Multi-currency: CSV currency column (feedback 10). null -> account currency / ledger base currency fallback.
  final String? currencyCode;

  const ImportTransaction({
    required this.type,
    required this.amount,
    this.currencyCode,
    this.categoryName,
    this.categoryKind,
    required this.happenedAt,
    this.note,
    this.accountName,
    this.fromAccountName,
    this.toAccountName,
    this.tagNames,
    this.categoryId,
    this.attachments,
    this.syncId,
  });
}

/// Unified import data format
class ImportData {
  final List<ImportAccount> accounts;
  final List<ImportCategory> categories;
  final List<ImportTag> tags;
  final List<ImportTransaction> transactions;

  /// Ledger name (optional, used to update ledger info)
  final String? ledgerName;
  /// Currency (optional, used to update ledger info)
  final String? currency;

  const ImportData({
    this.accounts = const [],
    this.categories = const [],
    this.tags = const [],
    this.transactions = const [],
    this.ledgerName,
    this.currency,
  });
}

/// Import result
class ImportResult {
  final int inserted;
  final int failed;

  const ImportResult({
    required this.inserted,
    required this.failed,
  });
}

// --- Data Import Service ---

/// General data import service
///
/// Provides unified import logic supporting:
/// - Account creation (globally deduplicated by name)
/// - Category creation (top-level first, then subcategories)
/// - Tag creation
/// - Transaction insertion (batch write)
/// - Tag association
class DataImportService {
  /// Import data to the specified ledger
  ///
  /// [repo] - Data repository
  /// [ledgerId] - Target ledger ID
  /// [data] - Import data
  /// [defaultCurrency] - Default currency (used for creating accounts)
  /// [onProgress] - Progress callback (done, total)
  /// [recordChanges] - Default true, registers with changeTracker when repo.insertTransactionsBatch is called.
  ///   Pass false for FullPull path to avoid pushing downloaded cloud data back up.
  Future<ImportResult> importData(
    BaseRepository repo,
    int ledgerId,
    ImportData data, {
    String defaultCurrency = 'INR',
    void Function(int done, int total)? onProgress,
    bool recordChanges = true,
  }) async {
    // 1. Update ledger info (if provided)
    if (data.ledgerName != null || data.currency != null) {
      try {
        await repo.updateLedger(
          id: ledgerId,
          name: data.ledgerName,
          currency: data.currency,
        );
      } catch (_) {}
    }

    // 2. Import accounts
    final accountNameToId = await importAccounts(
      repo,
      data.accounts,
      defaultCurrency: data.currency ?? defaultCurrency,
    );

    // 3. Import categories
    final categoryCache = await importCategories(repo, data.categories);

    // 4. Import tags
    final tagNameToId = await importTags(repo, data.tags);

    // 5. Import transactions
    final result = await importTransactions(
      repo,
      ledgerId,
      data.transactions,
      accountNameToId: accountNameToId,
      categoryCache: categoryCache,
      tagNameToId: tagNameToId,
      onProgress: onProgress,
      recordChanges: recordChanges,
    );

    return result;
  }

  /// Import accounts (globally deduplicated by name). public — also reused by sync_diff_service to avoid maintaining two sets.
  Future<Map<String, int>> importAccounts(
    BaseRepository repo,
    List<ImportAccount> accounts,
    {String defaultCurrency = 'INR'}
  ) async {
    final accountNameToId = <String, int>{};

    if (accounts.isEmpty) return accountNameToId;
    logger.info('AccountImport', 'Started importing accounts: ${accounts.length}');
    final sw = Stopwatch()..start();
    int created = 0;

    try {
      final existingAccounts = await repo.getAllAccounts();
      for (final acc in existingAccounts) {
        accountNameToId[acc.name] = acc.id;
      }

      for (final acc in accounts) {
        if (!accountNameToId.containsKey(acc.name)) {
          final id = await repo.createAccount(
            ledgerId: 0, // Accounts are independent, not bound to a ledger
            name: acc.name,
            type: acc.type ?? 'cash',
            currency: acc.currency ?? defaultCurrency,
            initialBalance: acc.initialBalance ?? 0.0,
          );
          accountNameToId[acc.name] = id;
          created++;
        }
      }
      logger.info('AccountImport',
          'Account import complete: Added=$created Existing=${accounts.length - created} TimeTaken=${sw.elapsedMilliseconds}ms');
    } catch (e, st) {
      logger.error('AccountImport', 'Account import failed', e, st);
    }

    return accountNameToId;
  }

  /// Import categories (top-level first, then subcategories). public — reused by sync_diff_service.
  Future<Map<String, int>> importCategories(
    BaseRepository repo,
    List<ImportCategory> categories,
  ) async {
    final categoryCache = <String, int>{}; // key: kind|name -> id

    if (categories.isEmpty) return categoryCache;
    logger.info('CategoryImport', 'Started importing categories: ${categories.length}');
    final sw = Stopwatch()..start();
    int created = 0;

    try {
      // Get all existing categories
      final existingExpense = await repo.getTopLevelCategories('expense');
      final existingIncome = await repo.getTopLevelCategories('income');
      final existingCategoryMap = <String, int>{};

      for (final cat in [...existingExpense, ...existingIncome]) {
        existingCategoryMap['${cat.kind}|${cat.name}'] = cat.id;
        // Get subcategories
        final subCats = await repo.getSubCategories(cat.id);
        for (final sub in subCats) {
          existingCategoryMap['${sub.kind}|${sub.name}'] = sub.id;
        }
      }

      // Separate top-level and subcategories
      final level1 = categories.where((c) => c.level == 1 || c.parentName == null).toList();
      final level2 = categories.where((c) => c.level == 2 && c.parentName != null).toList();

      // Import top-level categories
      for (final cat in level1) {
        final key = '${cat.kind}|${cat.name}';
        if (existingCategoryMap.containsKey(key)) {
          categoryCache[key] = existingCategoryMap[key]!;
        } else {
          final id = await repo.createCategory(
            name: cat.name,
            kind: cat.kind,
            icon: cat.icon,
            sortOrder: cat.sortOrder,
          );
          categoryCache[key] = id;
          created++;

          // Update icon if custom icon info is present
          if (cat.iconType != null && cat.iconType != 'material') {
            await repo.updateCategoryIcon(
              id,
              iconType: cat.iconType!,
              icon: cat.icon,
              customIconPath: cat.customIconPath,
              communityIconId: cat.communityIconId,
            );
          }
        }
      }

      // Import subcategories
      for (final cat in level2) {
        final key = '${cat.kind}|${cat.name}';
        if (existingCategoryMap.containsKey(key)) {
          categoryCache[key] = existingCategoryMap[key]!;
        } else {
          // Find parent category ID
          final parentKey = '${cat.kind}|${cat.parentName}';
          final parentId = categoryCache[parentKey];
          if (parentId != null) {
            final id = await repo.createSubCategory(
              parentId: parentId,
              name: cat.name,
              kind: cat.kind,
              icon: cat.icon,
              sortOrder: cat.sortOrder,
            );
            categoryCache[key] = id;

            // Update icon if custom icon info is present
            if (cat.iconType != null && cat.iconType != 'material') {
              await repo.updateCategoryIcon(
                id,
                iconType: cat.iconType!,
                icon: cat.icon,
                customIconPath: cat.customIconPath,
                communityIconId: cat.communityIconId,
              );
            }
          }
        }
      }
      logger.info('CategoryImport',
          'Category import complete: Added=$created Existing=${categories.length - created} TimeTaken=${sw.elapsedMilliseconds}ms');
    } catch (e, st) {
      logger.error('CategoryImport', 'Category import failed', e, st);
    }

    return categoryCache;
  }

  /// Import tags. public — reused by sync_diff_service.
  Future<Map<String, int>> importTags(
    BaseRepository repo,
    List<ImportTag> tags,
  ) async {
    final tagNameToId = <String, int>{};

    if (tags.isEmpty) return tagNameToId;

    logger.info('TagImport', 'Started importing tags: ${tags.length}');
    final sw = Stopwatch()..start();
    int created = 0;
    int updated = 0;

    try {
      final existingTags = await repo.getAllTags();
      final existingTagMap = <String, Tag>{};
      for (final tag in existingTags) {
        tagNameToId[tag.name] = tag.id;
        existingTagMap[tag.name] = tag;
      }

      // Single await loop — tag volume is typically small (<100), keeping it as is since there is no batch interface, but removing per-row
      // INFO logs: N tags would generate 3N INFO logs, flooding the logger queue and causing logs in subsequent import
      // phases to be drowned out, leading to user perception of "incomplete logs".
      for (final tag in tags) {
        if (!tagNameToId.containsKey(tag.name)) {
          final id = await repo.createTag(name: tag.name, color: tag.color);
          tagNameToId[tag.name] = id;
          created++;
        } else if (tag.color != null) {
          final existingTag = existingTagMap[tag.name];
          if (existingTag != null && existingTag.color != tag.color) {
            await repo.updateTag(existingTag.id, color: tag.color);
            updated++;
          }
        }
      }
      logger.info('TagImport',
          'Tag import complete: Added=$created Updated=$updated TimeTaken=${sw.elapsedMilliseconds}ms');
    } catch (e, st) {
      logger.error('TagImport', 'Tag import failed', e, st);
    }

    return tagNameToId;
  }

  /// Import transactions (unified batch path, tags/attachments are batch inserted along with transactions)
  ///
  /// **History**: Previously, transactions with "tags/attachments" used a single await path,
  ///   where `insertTransactionCompanion` → `updateTransactionTags` → `createAttachment`
  /// each opened their own BEGIN/COMMIT. With N+1 + nested transaction double amplification, 10,000 tagged data rows took dozens of minutes.
  ///
  /// **Now**: All use `insertTransactionsBatchWithRelations`, 500 rows per batch,
  /// batch inserting tx + tag + attachment + local_changes within a single db.transaction,
  /// collapsing N BEGIN/COMMIT/fsync operations into 1.
  ///
  /// public — reused by sync_diff_service.
  Future<ImportResult> importTransactions(
    BaseRepository repo,
    int ledgerId,
    List<ImportTransaction> transactions, {
    required Map<String, int> accountNameToId,
    required Map<String, int> categoryCache,
    required Map<String, int> tagNameToId,
    void Function(int done, int total)? onProgress,
    bool recordChanges = true,
  }) async {
    int inserted = 0;
    int failed = 0;
    int processed = 0;
    final total = transactions.length;
    logger.info('TxImport',
        'Started importing transactions: $total items (recordChanges=$recordChanges)');

    // v30 Transaction-level multi-currency (02 §6 Import Patch): Batch prefetch base currency / account currency / effective exchange rates,
    // fill currencyCode + nativeAmount per row, no longer falling back to NULL (NULL rows require L11 check
    // with join fallback, and foreign currency account import conversions would silently default to 1:1).
    final ledger = await repo.getLedgerById(ledgerId);
    final ledgerBase = ((ledger?.currency.isNotEmpty ?? false)
            ? ledger!.currency
            : 'INR')
        .toUpperCase();
    final accountCurrencyById = <int, String>{
      for (final a in await repo.getAllAccounts())
        a.id: (a.currency.isNotEmpty ? a.currency : ledgerBase).toUpperCase(),
    };
    Map<String, EffectiveRate> importRates = const {};
    try {
      final autos = await repo.getLatestAutoRates(ledgerBase);
      final overrides = await repo.getOverrides(ledgerBase);
      importRates = mergeEffectiveRates(
        autoRates: [
          for (final r in autos)
            (quote: r.quoteCurrency, rate: r.rate, rateDate: r.rateDate)
        ],
        overrides: [
          for (final o in overrides) (quote: o.quoteCurrency, rate: o.rate)
        ],
      );
    } catch (e) {
      logger.warning('TxImport', 'Failed to fetch exchange rates during import; foreign currency transactions will fall back to 1:1 pending L11 recovery: $e');
    }
    final overallSw = Stopwatch()..start();

    const batchSize = 500;
    // Batch buffer: list of txs + related data indexed by index within the batch
    final batchTx = <TransactionsCompanion>[];
    final batchTagsByIndex = <int, List<int>>{};
    final batchAttachmentsByIndex = <int, List<BatchAttachmentData>>{};

    final localCategoryCache = Map<String, int>.from(categoryCache);

    // Flush current buffer to repo. If an exception is caught, the entire batch is marked failed, and processing continues with the next batch.
    Future<void> flush() async {
      if (batchTx.isEmpty) return;
      final size = batchTx.length;
      final batchSw = Stopwatch()..start();
      try {
        final ids = await repo.insertTransactionsBatchWithRelations(
          transactions: List.of(batchTx),
          tagIdsByIndex: Map.of(batchTagsByIndex),
          attachmentsByIndex: Map.of(batchAttachmentsByIndex),
          recordChanges: recordChanges,
        );
        inserted += ids.length;
        logger.info('TxImport',
            'Flush batch: size=$size TimeTaken=${batchSw.elapsedMilliseconds}ms Cumulative=${processed + size}/$total');
      } catch (e, st) {
        logger.error('TxImport', 'Batch flush failed, $size items in this batch counted as failed', e, st);
        failed += size;
      }
      processed += size;
      batchTx.clear();
      batchTagsByIndex.clear();
      batchAttachmentsByIndex.clear();
      if (onProgress != null) onProgress(processed, total);
    }

    for (final tx in transactions) {
      // Resolve category ID
      int? categoryId;
      if (tx.categoryId != null) {
        categoryId = tx.categoryId;
      } else if (tx.categoryName != null && tx.categoryKind != null) {
        final key = '${tx.categoryKind}|${tx.categoryName}';
        categoryId = localCategoryCache[key];
        if (categoryId == null && tx.type != 'transfer') {
          try {
            categoryId = await repo.upsertCategory(
              name: tx.categoryName!,
              kind: tx.categoryKind!,
            );
            localCategoryCache[key] = categoryId;
          } catch (_) {}
        }
      }

      // Resolve account ID
      int? accountId;
      int? toAccountId;
      if (tx.type == 'transfer') {
        if (tx.fromAccountName != null) {
          accountId = accountNameToId[tx.fromAccountName];
          if (accountId == null) {
            failed++;
            processed++;
            continue;
          }
        }
        if (tx.toAccountName != null) {
          toAccountId = accountNameToId[tx.toAccountName];
          if (toAccountId == null) {
            failed++;
            processed++;
            continue;
          }
        }
      } else {
        if (tx.accountName != null) {
          accountId = accountNameToId[tx.accountName];
        }
      }

      // Resolve tag IDs — deduplicate using toSet().toList() since underlying batch insert does not check for duplicates
      final tagIds = <int>[];
      if (tx.tagNames != null) {
        for (final tagName in tx.tagNames!) {
          var tagId = tagNameToId[tagName];
          if (tagId == null) {
            try {
              final existingTag = await repo.getTagByName(tagName);
              if (existingTag != null) {
                tagId = existingTag.id;
              } else {
                tagId = await repo.createTag(name: tagName);
              }
              tagNameToId[tagName] = tagId;
            } catch (_) {}
          }
          if (tagId != null) {
            tagIds.add(tagId);
          }
        }
      }
      final uniqueTagIds = tagIds.toSet().toList();

      // v30: Transaction currency = CSV currency column (explicit, feedback 10) ?? account currency ?? base currency;
      // Conversion snapshot same currency = amount, foreign currency using effective rate, if unavailable = amount (recoverable via L11).
      final txCurrency = ((tx.currencyCode?.isNotEmpty ?? false)
              ? tx.currencyCode!
              : null) ??
          (accountId != null ? accountCurrencyById[accountId] : null) ??
          ledgerBase;
      final txNative = txCurrency == ledgerBase
          ? tx.amount
          : (computeNativeAmount(
                  amount: tx.amount,
                  accountCurrency: txCurrency,
                  ledgerBase: ledgerBase,
                  rates: importRates) ??
              tx.amount);

      // Build transaction record
      final txCompanion = TransactionsCompanion.insert(
        ledgerId: ledgerId,
        type: tx.type,
        amount: tx.amount,
        categoryId: d.Value(tx.type == 'transfer' ? null : categoryId),
        accountId: d.Value(accountId),
        toAccountId: d.Value(toAccountId),
        happenedAt: d.Value(tx.happenedAt),
        note: d.Value(tx.note),
        syncId: d.Value(tx.syncId),
        currencyCode: d.Value(txCurrency),
        nativeAmount: d.Value(txNative),
      );

      final indexInBatch = batchTx.length;
      batchTx.add(txCompanion);
      if (uniqueTagIds.isNotEmpty) {
        batchTagsByIndex[indexInBatch] = uniqueTagIds;
      }
      if (tx.attachments != null && tx.attachments!.isNotEmpty) {
        batchAttachmentsByIndex[indexInBatch] = tx.attachments!
            .map((a) => BatchAttachmentData(
                  fileName: a.fileName,
                  originalName: a.originalName,
                  fileSize: a.fileSize,
                  width: a.width,
                  height: a.height,
                  sortOrder: a.sortOrder,
                  cloudFileId: a.cloudFileId,
                  cloudSha256: a.cloudSha256,
                ))
            .toList();
      }

      if (batchTx.length >= batchSize) {
        await flush();
      }
    }

    // Flush remaining
    await flush();

    logger.info('TxImport',
        'Transaction import complete: Total=$total Inserted=$inserted Failed=$failed TotalTime=${overallSw.elapsedMilliseconds}ms');
    return ImportResult(inserted: inserted, failed: failed);
  }
}

/// Global singleton
final dataImportService = DataImportService();

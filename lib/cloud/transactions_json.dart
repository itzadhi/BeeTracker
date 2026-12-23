import 'dart:convert';
import 'package:drift/drift.dart' as drift;
import '../data/db.dart';
import '../data/repositories/base_repository.dart';
import '../services/data_import_service.dart';
import '../utils/app_localizations_resolver.dart';
import '../services/system/logger_service.dart';

/// JSON import/export utility for ledger transaction data
///
/// Used to serialize and deserialize transaction data during cloud synchronization

// --- String Sanitization ---

/// Cleans control characters from strings to prevent JSON parsing errors
String _sanitizeString(String? input) {
  if (input == null) return '';
  // Remove all control characters (ASCII 0-31, except common tabs, newlines, etc.)
  // and replace newlines and tabs with spaces
  return input
      .replaceAll(RegExp(r'[\x00-\x08\x0B-\x0C\x0E-\x1F\x7F]'), '')
      .replaceAll('\n', ' ')
      .replaceAll('\r', ' ')
      .replaceAll('\t', ' ')
      .trim();
}

// --- Export ---

/// Exports ledger transaction data as a JSON string
///
/// [db] - Database instance
/// [ledgerId] - Ledger ID
///
/// Returns JSON containing the following fields:
/// - version: Data format version (currently 4)
/// - exportedAt: Export timestamp
/// - ledgerId: Ledger ID
/// - ledgerName: Ledger name
/// - currency: Currency
/// - count: Number of transactions
/// - accounts: List of accounts (name, type, currency, initialBalance)
/// - categories: List of categories (name, kind, level, icon, parentName)
/// - tags: List of tags (name, color)
/// - items: Transaction details (type, amount, categoryName, categoryKind, happenedAt, note, tags)
Future<String> exportTransactionsJson(BeeDatabase db, int ledgerId) async {
  logger.debug('TransactionsJson', 'Starting export for ledger $ledgerId');

  final txs = await (db.select(db.transactions)
        ..where((t) => t.ledgerId.equals(ledgerId)))
      .get();

  logger.debug('TransactionsJson', 'Ledger $ledgerId has ${txs.length} transactions');

  // Stable sorting to avoid order differences caused by different platforms/queries
  txs.sort((a, b) {
    final c = a.happenedAt.compareTo(b.happenedAt);
    if (c != 0) return c;
    return a.id.compareTo(b.id);
  });

  // Get tags for all transactions (batch query)
  final txIds = txs.map((t) => t.id).toList();
  final tagsMap = <int, List<Tag>>{}; // transactionId -> tags
  final allUsedTags = <int, Tag>{}; // tagId -> tag (used for exporting tag list)

  if (txIds.isNotEmpty) {
    // Batch query tag associations for all transactions
    final tagRelations = await (db.select(db.transactionTags)
          ..where((tt) => tt.transactionId.isIn(txIds)))
        .get();

    // Get all used tag IDs
    final usedTagIds = tagRelations.map((r) => r.tagId).toSet();
    if (usedTagIds.isNotEmpty) {
      final tags = await (db.select(db.tags)
            ..where((t) => t.id.isIn(usedTagIds.toList())))
          .get();
      for (final tag in tags) {
        allUsedTags[tag.id] = tag;
      }

      // Build transactionId -> tags mapping
      for (final rel in tagRelations) {
        final tag = allUsedTags[rel.tagId];
        if (tag != null) {
          tagsMap.putIfAbsent(rel.transactionId, () => []).add(tag);
        }
      }
    }
  }

  // Map categoryId -> name/kind for used categories
  final usedCatIds = txs.map((t) => t.categoryId).whereType<int>().toSet();
  final cats = <int, Map<String, dynamic>>{};
  final allCategoriesSet = <int>{}; // Store all related category IDs (including parent categories)

  for (final cid in usedCatIds) {
    final c = await (db.select(db.categories)..where((c) => c.id.equals(cid)))
        .getSingleOrNull();
    if (c != null) {
      final sanitizedName = _sanitizeString(c.name);
      cats[cid] = {"name": sanitizedName, "kind": c.kind};
      allCategoriesSet.add(cid);

      // If it is a subcategory, its parent category also needs to be exported
      if (c.level == 2 && c.parentId != null) {
        allCategoriesSet.add(c.parentId!);
      }
    }
  }

  // v1.15.0: Export accounts used in this ledger's transactions (including toAccountId for transfers)
  // Needs to be queried before exporting items so account names can be added
  final usedAccountIds = <int>{};
  for (final t in txs) {
    if (t.accountId != null) usedAccountIds.add(t.accountId!);
    if (t.toAccountId != null) usedAccountIds.add(t.toAccountId!);
  }
  final accounts = <Account>[];
  final accountIdToName = <int, String>{}; // Account ID -> Name mapping
  for (final aid in usedAccountIds) {
    final a = await (db.select(db.accounts)..where((a) => a.id.equals(aid)))
        .getSingleOrNull();
    if (a != null) {
      accounts.add(a);
      accountIdToName[a.id] = _sanitizeString(a.name);
    }
  }
  final accountItems = accounts
      .map((a) => {
            'name': _sanitizeString(a.name),
            'type': a.type,
            'currency': a.currency,
            'initialBalance': a.initialBalance,
          })
      .toList();

  final items = txs.map((t) {
    // Safely get category info (category may have been deleted)
    final catInfo = t.categoryId != null ? cats[t.categoryId] : null;

    // Log transactions with missing categories (for debugging data issues)
    if (t.categoryId != null && catInfo == null) {
      logger.warning('TransactionsJson',
        'Transaction ${t.id} references non-existent category ${t.categoryId}, '
        'amount=${t.amount}, note=${t.note}, happenedAt=${t.happenedAt}');
    }

    final item = <String, dynamic>{
      'type': t.type,
      'amount': t.amount,
      'categoryName': catInfo?['name'],
      'categoryKind': catInfo?['kind'],
      'happenedAt': t.happenedAt.toUtc().toIso8601String(),
      'note': _sanitizeString(t.note),
      if (t.syncId != null) 'syncId': t.syncId,
    };

    // Add account information
    if (t.type == 'transfer') {
      // Transfer: add source and target accounts
      if (t.accountId != null) {
        item['fromAccountName'] = accountIdToName[t.accountId];
      }
      if (t.toAccountId != null) {
        item['toAccountName'] = accountIdToName[t.toAccountId];
      }
    } else {
      // Income or Expense: add account
      if (t.accountId != null) {
        item['accountName'] = accountIdToName[t.accountId];
      }
    }

    // Add tags (comma-separated tag names)
    final txTags = tagsMap[t.id];
    if (txTags != null && txTags.isNotEmpty) {
      item['tags'] = txTags.map((tag) => _sanitizeString(tag.name)).join(',');
    }

    return item;
  }).toList();

  // v1.20.0: Export attachment metadata
  final attachmentsMap = <int, List<Map<String, dynamic>>>{}; // transactionId -> attachments
  if (txIds.isNotEmpty) {
    final allAttachments = await (db.select(db.transactionAttachments)
          ..where((a) => a.transactionId.isIn(txIds)))
        .get();
    for (final a in allAttachments) {
      final attMap = <String, dynamic>{
        'fileName': a.fileName,
        'originalName': a.originalName,
        'fileSize': a.fileSize,
        'width': a.width,
        'height': a.height,
        'sortOrder': a.sortOrder,
      };
      if (a.cloudFileId != null) attMap['cloudFileId'] = a.cloudFileId;
      if (a.cloudSha256 != null) attMap['cloudSha256'] = a.cloudSha256;
      attachmentsMap.putIfAbsent(a.transactionId, () => []).add(attMap);
    }
  }

  // Add attachment information to the corresponding transaction item
  for (int i = 0; i < txs.length; i++) {
    final txId = txs[i].id;
    if (attachmentsMap.containsKey(txId)) {
      items[i]['attachments'] = attachmentsMap[txId];
    }
  }

  // ledger meta (fallback to first/default ledger if ledgerId is stale)
  var ledger = await (db.select(db.ledgers)
        ..where((l) => l.id.equals(ledgerId)))
      .getSingleOrNull();
  if (ledger == null) {
    final allLedgers = await db.select(db.ledgers).get();
    if (allLedgers.isNotEmpty) {
      ledger = allLedgers.first;
    } else {
      final newId = await db.into(db.ledgers).insert(
            LedgersCompanion.insert(
              name: 'Default Ledger',
              currency: const drift.Value('INR'),
            ),
          );
      ledger = await (db.select(db.ledgers)
            ..where((l) => l.id.equals(newId)))
          .getSingleOrNull();
    }
  }

  // Build categories array (including icon, level, and parent category info)
  final categoryItems = <Map<String, dynamic>>[];
  final allCategoriesList = await (db.select(db.categories)
        ..where((c) => c.id.isIn(allCategoriesSet.toList())))
      .get();

  // Export primary categories first, then secondary categories (to make it easier to create parent categories first during import)
  allCategoriesList.sort((a, b) {
    if (a.level != b.level) return a.level.compareTo(b.level);
    return a.id.compareTo(b.id);
  });

  for (final cat in allCategoriesList) {
    final categoryItem = <String, dynamic>{
      'name': _sanitizeString(cat.name),
      'kind': cat.kind,
      'level': cat.level,
      'sortOrder': cat.sortOrder, // Save sort order
      'iconType': cat.iconType, // Icon type: material / custom / community
    };

    // Add icon information (if present)
    if (cat.icon != null && cat.icon!.isNotEmpty) {
      categoryItem['icon'] = cat.icon;
    }

    // Add custom icon path (if present)
    if (cat.customIconPath != null && cat.customIconPath!.isNotEmpty) {
      categoryItem['customIconPath'] = cat.customIconPath;
    }

    // Add community icon ID (if present)
    if (cat.communityIconId != null && cat.communityIconId!.isNotEmpty) {
      categoryItem['communityIconId'] = cat.communityIconId;
    }

    // Add parent category name (if it's a subcategory)
    if (cat.level == 2 && cat.parentId != null) {
      final parentCat = allCategoriesList.firstWhere(
        (c) => c.id == cat.parentId,
        orElse: () => allCategoriesList.first, // Should not happen
      );
      categoryItem['parentName'] = _sanitizeString(parentCat.name);
    }

    categoryItems.add(categoryItem);
  }

  // Build tag list
  final tagItems = allUsedTags.values.map((tag) {
    final tagItem = <String, dynamic>{
      'name': _sanitizeString(tag.name),
    };
    if (tag.color != null && tag.color!.isNotEmpty) {
      tagItem['color'] = tag.color;
    }
    return tagItem;
  }).toList();

  // Check if ledger exists
  if (ledger == null) {
    logger.error('TransactionsJson', 'Ledger $ledgerId does not exist!');
    throw Exception(resolveAppLocalizations(null).ledgerMissing);
  }

  final payload = {
    'version': 6, // Version upgrade, added syncId for cross-device sync
    'exportedAt': DateTime.now().toUtc().toIso8601String(),
    'ledgerId': ledgerId,
    'ledgerName': ledger.name,
    'currency': ledger.currency,
    'monthStartDay': ledger.monthStartDay,
    'count': items.length,
    'accounts': accountItems,
    'categories': categoryItems,
    'tags': tagItems, // Added: tag information
    'items': items,
  };

  logger.debug('TransactionsJson', 'Export complete: ${items.length} transactions, ${categoryItems.length} categories');
  return jsonEncode(payload);
}

// --- Import ---

/// Converts JSON data to a unified ImportData format
ImportData parseJsonToImportData(String jsonStr) {
  final data = jsonDecode(jsonStr) as Map<String, dynamic>;

  // Parse accounts
  final accounts = <ImportAccount>[];
  final jsonAccounts = data['accounts'] as List?;
  if (jsonAccounts != null) {
    for (final acc in jsonAccounts.cast<Map<String, dynamic>>()) {
      accounts.add(ImportAccount(
        name: acc['name'] as String,
        type: acc['type'] as String?,
        currency: acc['currency'] as String?,
        initialBalance: (acc['initialBalance'] as num?)?.toDouble(),
      ));
    }
  }

  // Parse categories
  final categories = <ImportCategory>[];
  final jsonCategories = data['categories'] as List?;
  if (jsonCategories != null) {
    for (final cat in jsonCategories.cast<Map<String, dynamic>>()) {
      categories.add(ImportCategory(
        name: cat['name'] as String,
        kind: cat['kind'] as String,
        level: cat['level'] as int? ?? 1,
        sortOrder: cat['sortOrder'] as int? ?? 0,
        icon: cat['icon'] as String?,
        parentName: cat['parentName'] as String?,
        iconType: cat['iconType'] as String?,
        customIconPath: cat['customIconPath'] as String?,
        communityIconId: cat['communityIconId'] as String?,
      ));
    }
  }

  // Parse tags
  final tags = <ImportTag>[];
  final jsonTags = data['tags'] as List?;
  if (jsonTags != null) {
    for (final tag in jsonTags.cast<Map<String, dynamic>>()) {
      tags.add(ImportTag(
        name: tag['name'] as String,
        color: tag['color']?.toString(),
      ));
    }
  }

  // Parse transactions
  final transactions = <ImportTransaction>[];
  final jsonItems = data['items'] as List?;
  if (jsonItems != null) {
    for (final it in jsonItems.cast<Map<String, dynamic>>()) {
      // Parse tag name list
      List<String>? tagNames;
      final tagsStr = it['tags'] as String?;
      if (tagsStr != null && tagsStr.trim().isNotEmpty) {
        tagNames = tagsStr.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
      }

      // Parse attachment metadata
      List<ImportAttachment>? attachments;
      final jsonAttachments = it['attachments'] as List?;
      if (jsonAttachments != null && jsonAttachments.isNotEmpty) {
        attachments = jsonAttachments.cast<Map<String, dynamic>>().map((a) {
          return ImportAttachment(
            fileName: a['fileName'] as String,
            originalName: a['originalName'] as String?,
            fileSize: a['fileSize'] as int?,
            width: a['width'] as int?,
            height: a['height'] as int?,
            sortOrder: a['sortOrder'] as int? ?? 0,
            cloudFileId: a['cloudFileId'] as String?,
            cloudSha256: a['cloudSha256'] as String?,
          );
        }).toList();
      }

      final type = it['type'] as String;
      transactions.add(ImportTransaction(
        type: type,
        amount: (it['amount'] as num).toDouble(),
        categoryName: it['categoryName'] as String?,
        categoryKind: it['categoryKind'] as String?,
        happenedAt: DateTime.parse(it['happenedAt'] as String).toLocal(),
        note: it['note'] as String?,
        // Account information: use fromAccountName/toAccountName for transfers, accountName otherwise
        accountName: type != 'transfer' ? it['accountName'] as String? : null,
        fromAccountName: type == 'transfer' ? it['fromAccountName'] as String? : null,
        toAccountName: type == 'transfer' ? it['toAccountName'] as String? : null,
        tagNames: tagNames,
        attachments: attachments,
        syncId: it['syncId'] as String?,
      ));
    }
  }

  // monthStartDay is present in the export payload, but intentionally not read here -- restoration path is
  // handled by syncLedgersFromServer (see .docs/period-start-date/design.md §4).
  return ImportData(
    accounts: accounts,
    categories: categories,
    tags: tags,
    transactions: transactions,
    ledgerName: data['ledgerName'] as String?,
    currency: data['currency'] as String?,
  );
}

/// Parses JSON and performs incremental import
///
/// [repo] - Data repository
/// [ledgerId] - Target ledger ID
/// [jsonStr] - JSON string
/// [onProgress] - Progress callback (processed count, total count)
///
/// Returns (inserted,) tuple:
/// - inserted: Number of newly added items
Future<({int inserted})> importTransactionsJson(
  BaseRepository repo,
  int ledgerId,
  String jsonStr, {
  void Function(int done, int total)? onProgress,
  bool recordChanges = true,
}) async {
  // 1. Parse JSON into unified format
  final importData = parseJsonToImportData(jsonStr);

  // 2. Use unified import service
  // [recordChanges] defaults to true for CSV import compatibility (`data_import_service`
  // writes local_changes via LocalRepository so local changes can be pushed to the cloud).
  // SyncEngine.runFullPull takes the "pull data from cloud" path and explicitly passes false to avoid reverse flow.
  final result = await dataImportService.importData(
    repo,
    ledgerId,
    importData,
    defaultCurrency: importData.currency ?? 'INR',
    onProgress: onProgress,
    recordChanges: recordChanges,
  );

  return (inserted: result.inserted,);
}

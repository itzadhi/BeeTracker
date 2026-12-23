import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/db.dart';
import '../data/repositories/local/local_repository.dart';
import '../utils/shared_ledger_picker_filter.dart';
import 'database_providers.dart';
import 'shared_ledger_providers.dart';

/// Tag list refresh trigger
final tagListRefreshProvider = StateProvider<int>((ref) => 0);

/// Whether the current ledger allows creating tags in the tag selector.
///
/// Tags remain user-scoped; editors in a shared ledger can only use tags synced by the owner,
/// and therefore cannot create their own tags during the shared ledger transaction flow.
final canCreateTagForCurrentLedgerProvider = Provider<bool>((ref) {
  // When switching ledgers triggers a reload, Riverpod retains the previous value; permission checks cannot reuse
  // the previous personal/owner ledger, otherwise the short window entering an editor ledger would still expose the creation entry.
  final ledger = ref.watch(currentLedgerProvider).unwrapPrevious().valueOrNull;
  if (ledger == null) return false;
  return !ledger.isShared || ledger.myRole == 'owner';
});

/// All tags list Provider (reactive)
final allTagsStreamProvider = StreamProvider<List<Tag>>((ref) {
  ref.watch(tagListRefreshProvider);
  final repo = ref.watch(repositoryProvider);
  return repo.watchAllTags();
});

/// All tags list Provider (Future version)
final allTagsProvider = FutureProvider<List<Tag>>((ref) async {
  ref.watch(tagListRefreshProvider);
  final repo = ref.watch(repositoryProvider);
  return await repo.getAllTags();
});

/// §7 Shared ledger picker: tags filtered by current ledger.
/// Editor + shared ledger -> view only owner mirror tags; personal ledger / owner -> exclude mirror.
final tagsForCurrentLedgerProvider = FutureProvider<List<Tag>>((ref) =>
    ref.watch(tagsForLedgerProvider(ref.watch(currentLedgerIdProvider)).future));

final tagsForLedgerProvider = FutureProvider.family<List<Tag>, int>((ref, ledgerId) async {
  ref.watch(tagListRefreshProvider);
  ref.watch(sharedResourceRefreshProvider);
  final repo = ref.watch(repositoryProvider);
  final all = await repo.getAllTags();
  if (repo is! LocalRepository) return all;
  final ctx = await repo.db.loadLedgerPickerContext(ledgerId);
  return repo.db.filterTagsForLedger(all, ctx);
});

/// Tag list with stats Provider (reactive)
/// Returns each tag and its associated transaction count
final tagsWithStatsProvider = StreamProvider<List<({Tag tag, int transactionCount})>>((ref) {
  ref.watch(tagListRefreshProvider);
  // §7 Decision v25: Owner resources do not mirror the main table; management page reads main tags directly.
  final repo = ref.watch(repositoryProvider);
  return repo.watchTagsWithStats();
});

/// Transaction-associated tags Provider
/// Gets all tags for a transaction based on transaction ID
final transactionTagsProvider = StreamProvider.family<List<Tag>, int>((ref, transactionId) {
  final repo = ref.watch(repositoryProvider);
  return repo.watchTagsForTransaction(transactionId);
});

/// Tag detail Provider (reactive)
final tagDetailProvider = StreamProvider.family<Tag?, int>((ref, tagId) {
  final repo = ref.watch(repositoryProvider);
  return repo.watchTag(tagId);
});

/// Tag stats Provider
/// Returns transaction count, total expense, and total income for a tag
final tagStatsProvider = FutureProvider.family<({int count, double expense, double income}), int>((ref, tagId) async {
  ref.watch(tagListRefreshProvider);
  final repo = ref.watch(repositoryProvider);
  return await repo.getTagStats(tagId);
});

/// Transaction list under tag Provider (reactive)
final tagTransactionsProvider = StreamProvider.family<List<Transaction>, int>((ref, tagId) {
  final repo = ref.watch(repositoryProvider);
  return repo.watchTransactionsByTag(tagId);
});

/// Batch fetch tags for multiple transactions Provider
/// Used for transaction list optimization to avoid N+1 queries
final batchTransactionTagsProvider = FutureProvider.family<Map<int, List<Tag>>, List<int>>((ref, transactionIds) async {
  if (transactionIds.isEmpty) return {};
  final repo = ref.watch(repositoryProvider);
  return await repo.getTagsForTransactions(transactionIds);
});

/// §7 Shared ledger picker use: recently used tags filtered by current ledger.
///
/// Both branches take their own fetching path, **not sharing** `filterTagsForLedger` (#443):
/// - Personal ledger / Owner -> Main table `getRecentlyUsedTags` (tags ⨝ transaction_tags).
/// - Shared ledger Editor -> `recentSharedTagsForLedger`, fetched from TransactionTagOverrides.
///   Editor's tag associations are not in the main table, and `filterTagsForLedger` has the semantic
///   of "discarding input parameter and returning full mirror", feeding the recent subset into it would
///   be amplified to full size, making "recently used" identical to "all tags".
final recentTagsForCurrentLedgerProvider = FutureProvider<List<Tag>>((ref) async {
  ref.watch(tagListRefreshProvider);
  ref.watch(sharedResourceRefreshProvider);
  final repo = ref.watch(repositoryProvider);
  if (repo is! LocalRepository) return repo.getRecentlyUsedTags(limit: 10);
  final ledgerId = ref.watch(currentLedgerIdProvider);
  final ctx = await repo.db.loadLedgerPickerContext(ledgerId);
  if (ctx != null && ctx.isEditorInShared && ctx.ledgerSyncId != null) {
    return repo.db.recentSharedTagsForLedger(
      ledgerId: ledgerId,
      ledgerSyncId: ctx.ledgerSyncId!,
      limit: 10,
    );
  }
  return repo.getRecentlyUsedTags(limit: 10);
});

/// Recently used tags Provider
/// Used for quick selection in the tag selector
final recentlyUsedTagsProvider = FutureProvider<List<Tag>>((ref) async {
  ref.watch(tagListRefreshProvider);
  final repo = ref.watch(repositoryProvider);
  return await repo.getRecentlyUsedTags(limit: 10);
});

/// Tag search results Provider
/// Searches tags based on keyword
final tagSearchResultsProvider = FutureProvider.family<List<Tag>, String>((ref, keyword) async {
  final allTags = await ref.watch(allTagsProvider.future);

  if (keyword.isEmpty) {
    return allTags;
  }

  final lowerKeyword = keyword.toLowerCase();
  return allTags.where((tag) =>
    tag.name.toLowerCase().contains(lowerKeyword)
  ).toList();
});

/// Check if tag name is duplicate Provider
final isTagNameDuplicateProvider = FutureProvider.family<bool, ({String name, int? excludeId})>((ref, params) async {
  final repo = ref.watch(repositoryProvider);
  return await repo.isTagNameDuplicate(name: params.name, excludeId: params.excludeId);
});

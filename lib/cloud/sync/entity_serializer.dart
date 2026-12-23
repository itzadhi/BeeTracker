import 'dart:convert';

import '../../data/db.dart';
import '../../utils/credit_card_statement.dart';

/// Entity serialization utility
/// Converts local Drift entities to JSON payloads (for sync push)
/// and restores JSON payloads to local entities
class EntitySerializer {
  // ==================== Transaction ====================

  static Map<String, dynamic> serializeTransaction(
    Transaction tx, {
    String? categoryName,
    String? categoryKind,
    String? categorySyncId,
    String? accountName,
    String? accountSyncId,
    String? fromAccountName,
    String? fromAccountSyncId,
    String? toAccountName,
    String? toAccountSyncId,
    String? ledgerSyncId,
    List<String>? tagNames,
    List<String>? tagSyncIds,
    List<Map<String, dynamic>>? attachments,
  }) {
    // Both *Name and *Id (syncId) are sent to the server. Server-side read will prioritize querying by id
    // for the current entity's name in the snapshot, with the name field serving only as a history/compatibility fallback. This way, any
    // entity renaming does not rely on "cascade rewriting at each reference site", fulfilling the promise of
    // "getting the real-time name by id".
    //
    // ledgerSyncId is crucial across devices: the outer ledger_id of the change log is the pusher's local
    // int id, which the peer device might not match; carrying the ledger's syncId in the payload allows the peer
    // on apply to first find the local ledger by syncId, then fallback to the int id.
    return {
      'syncId': tx.syncId,
      if (tx.recurringId != null) 'localRecurringOrigin': true,
      'type': tx.type,
      'amount': tx.amount,
      'happenedAt': tx.happenedAt.toUtc().toIso8601String(),
      'note': tx.note,
      // Transaction flags (D2 two independent bools). camelCase keys aligned with the server side
      // _LEDGER_MERGE_SPECS / projection upsert — changing key names will cause flags to be silently lost across devices.
      'excludeFromStats': tx.excludeFromStats,
      'excludeFromBudget': tx.excludeFromBudget,
      // v30 transaction-level multi-currency: original currency + ledger base currency snapshot (aligned with server 0018 two columns).
      // Send only when present: NULL sent out will be treated by server merge as "no update" (None filtered out),
      // semantic equivalence; omission keeps the payload clean.
      if (tx.currencyCode != null) 'currencyCode': tx.currencyCode,
      if (tx.nativeAmount != null) 'nativeAmount': tx.nativeAmount,
      if (ledgerSyncId != null && ledgerSyncId.isNotEmpty)
        'ledgerSyncId': ledgerSyncId,
      'categoryName': categoryName,
      'categoryKind': categoryKind,
      if (categorySyncId != null && categorySyncId.isNotEmpty)
        'categoryId': categorySyncId,
      // Use an empty string instead of omitting the field / null when null. Server _merge_from_spec filters
      // None but does not filter empty strings. Empty string in upsert_tx goes to _as_str("") → None, projection
      // writes NULL. This is the only path for "user selects 'no account' / 'clear account' on mobile" to convey to the server
      // — field omission / None are both treated by merge as "no update", and the old account
      // is preserved forever. account_name must also be an empty string, otherwise you would see an inconsistent state where
      // account_sync_id=NULL but account_name="Cash" (web shows account name still present = looks like it wasn't refreshed).
      // The initial state of tx having no account (never selected before) is equivalent to "cleared", also following this logic, harmless.
      'accountName': accountName ?? '',
      'accountId': accountSyncId ?? '',
      'fromAccountName': fromAccountName ?? '',
      'fromAccountId': fromAccountSyncId ?? '',
      'toAccountName': toAccountName ?? '',
      'toAccountId': toAccountSyncId ?? '',
      // A supplied empty collection clears the relationship. Omitting both
      // keys leaves tags untouched in a partial change.
      if (tagNames != null) 'tags': tagNames.join(','),
      if (tagSyncIds != null) 'tagIds': tagSyncIds,
      // Even if it is `[]` it must be written out, and cannot become null and be filtered out by if-spread. Otherwise
      // when end A deletes all attachments, the payload has no attachments field at all → end B cannot
      // distinguish between "no attachment info sent" and "all deleted", and B would never sync the deletion.
      if (attachments != null) 'attachments': attachments,
    };
  }

  // ==================== Account ====================

  static Map<String, dynamic> serializeAccount(
    Account account, {
    String? billingDayRule,
  }) {
    final validBillingDayRule =
        CreditBillingDayRule.tryFromStorage(billingDayRule)?.storageValue;
    return {
      'syncId': account.syncId,
      'name': account.name,
      'type': account.type,
      'currency': account.currency,
      'initialBalance': account.initialBalance,
      'sortOrder': account.sortOrder,
      if (account.creditLimit != null) 'creditLimit': account.creditLimit,
      if (account.billingDay != null) 'billingDay': account.billingDay,
      if (account.paymentDueDay != null) 'paymentDueDay': account.paymentDueDay,
      // Credit card billing day consumption attribution preference (#697): sent only for credit cards and when a valid value is explicitly configured,
      // when key is missing, server _USER_MERGE_SPECS preserves existing cloud preferences.
      if (account.type == 'credit_card' && validBillingDayRule != null)
        'billingDayRule': validBillingDayRule,
      if (account.bankName != null) 'bankName': account.bankName,
      if (account.cardLastFour != null) 'cardLastFour': account.cardLastFour,
      if (account.note != null) 'note': account.note,
      // Account hidden (#240). Non-null bool + default false, like billing flags
      // excludeFromStats/excludeFromBudget 无条件发送(不用 if-null 省略)。
      'hidden': account.hidden,
    };
  }

  // ==================== ExchangeRateOverride ====================

  /// Fields correspond 1:1 with server-side projection.upsert_exchange_rate_override;
  /// Direction: 1 quote = rate base.
  static Map<String, dynamic> serializeExchangeRateOverride(
      ExchangeRateOverride o) {
    return {
      'syncId': o.syncId,
      'baseCurrency': o.baseCurrency,
      'quoteCurrency': o.quoteCurrency,
      'rate': o.rate,
      'updatedAt': (o.updatedAt ?? DateTime.now().toUtc()).toIso8601String(),
    };
  }

  // ==================== Category ====================

  static Map<String, dynamic> serializeCategory(
    Category category, {
    String? parentName,
    String? parentSyncId,
    String? iconCloudFileId,
    String? iconCloudSha256,
  }) {
    return {
      'syncId': category.syncId,
      'name': category.name,
      'kind': category.kind,
      'level': category.level,
      'sortOrder': category.sortOrder,
      'icon': category.icon,
      'iconType': category.iconType,
      if (category.customIconPath != null)
        'customIconPath': category.customIconPath,
      if (category.communityIconId != null)
        'communityIconId': category.communityIconId,
      // Reference after custom icon upload to cloud, allowing the web side to pull the corresponding file directly.
      if (iconCloudFileId != null) 'iconCloudFileId': iconCloudFileId,
      if (iconCloudSha256 != null) 'iconCloudSha256': iconCloudSha256,
      if (parentName != null)
        'parentName': parentName
      else if (category.level == 1 && category.parentId == null)
        'parentName': '',
    // Shared ledger subcategory: parent's stable syncId, directly used by server-side projection.upsert_category,
    // no longer relying on parent_name reverse lookup (more stable in same-name + rename scenarios).
    // When a subcategory is upgraded to a primary category (level==1, parentId==null), explicitly send an empty string to clear the old cloud parent reference.
      if (parentSyncId != null)
        'parentSyncId': parentSyncId
      else if (category.level == 1 && category.parentId == null)
        'parentSyncId': '',
    };
  }

  // ==================== Tag ====================

  static Map<String, dynamic> serializeTag(Tag tag) {
    return {
      'syncId': tag.syncId,
      'name': tag.name,
      if (tag.color != null) 'color': tag.color,
      'sortOrder': tag.sortOrder,
    };
  }

  // ==================== Ledger ====================

  /// Cross-device payload for ledger metadata (name / currency / month start day). Field names align with server
  /// `WriteLedgerMetaUpdateRequest`, server materialize will use these fields
  /// to update top-level `ledgerName` / `currency` of `ledger_snapshot`.
  /// `monthStartDay` aligns with server `ReadLedgerOut.month_start_day` (1-28).
  static Map<String, dynamic> serializeLedger(Ledger ledger) {
    return {
      'syncId': ledger.syncId,
      'ledgerName': ledger.name,
      'currency': ledger.currency,
      'monthStartDay': ledger.monthStartDay,
    };
  }

  // ==================== Budget ====================

  /// Cross-device sync payload for budget. ledgerSyncId / categorySyncId are used by peer apply
  /// to align local int ids (same approach as transaction payload). categoryId
  /// has a value only for category budgets.
  static Map<String, dynamic> serializeBudget(
    Budget budget, {
    String? ledgerSyncId,
    String? categorySyncId,
  }) {
    return {
      'syncId': budget.syncId,
      if (ledgerSyncId != null && ledgerSyncId.isNotEmpty)
        'ledgerSyncId': ledgerSyncId,
      'type': budget.type,
      if (categorySyncId != null && categorySyncId.isNotEmpty)
        'categoryId': categorySyncId,
      'amount': budget.amount,
      'period': budget.period,
      'startDay': budget.startDay,
      'enabled': budget.enabled,
    };
  }

  // ==================== JSON Encode ====================

  static String toJsonString(Map<String, dynamic> payload) {
    return jsonEncode(payload);
  }

  static Map<String, dynamic> fromJsonString(String json) {
    return jsonDecode(json) as Map<String, dynamic>;
  }
}

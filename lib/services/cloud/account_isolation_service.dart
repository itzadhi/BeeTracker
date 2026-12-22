import 'package:shared_preferences/shared_preferences.dart';

import '../../data/db.dart';
import '../system/logger_service.dart';
import '../ui/avatar_service.dart';

/// Ensures local SQLite records, avatar files, and user preferences never leak
/// between different authenticated accounts on the same device.
class AccountIsolationService {
  AccountIsolationService._();

  static const String activeLocalUserKey = 'active_local_user_id';

  /// Wipes all user-scoped local SQLite data and cached profile identity if
  /// [userId] differs from the previously active local user.
  static Future<bool> ensureIsolatedForUser(
    BeeDatabase db,
    String userId,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final previous = prefs.getString(activeLocalUserKey);
    if (previous != null && previous.isNotEmpty && previous != userId) {
      logger.info(
        'Isolation',
        'Account changed ($previous -> $userId); wiping previous local user data',
      );
      await clearLocalUserData(db);
      final updatedPrefs = await SharedPreferences.getInstance();
      await updatedPrefs.setString(activeLocalUserKey, userId);
      return true;
    }
    if (previous != userId) {
      await prefs.setString(activeLocalUserKey, userId);
    }
    return false;
  }

  /// Clears all user-scoped tables in Drift SQLite, cached avatar, and user
  /// identity prefs on logout or account switch.
  static Future<void> clearLocalUserData(BeeDatabase db) async {
    await db.transaction(() async {
      await db.delete(db.transactionTags).go();
      await db.delete(db.transactionAttachments).go();
      await db.delete(db.transactions).go();
      await db.delete(db.budgets).go();
      await db.delete(db.recurringTransactions).go();
      await db.delete(db.accounts).go();
      await db.delete(db.categories).go();
      await db.delete(db.tags).go();
      await db.delete(db.ledgers).go();
    });

    try {
      await AvatarService.deleteAvatar();
    } catch (e) {
      logger.warning('Isolation', 'Failed to delete local avatar: $e');
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('displayName');
    await prefs.remove(activeLocalUserKey);
    await prefs.remove('current_ledger_id');
  }
}

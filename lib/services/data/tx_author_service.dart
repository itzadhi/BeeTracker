// Shared ledger: backfill creator / editor after local tx write.
// Do not block main flow — if auth is unavailable / single-user ledger scenario, skip silently without throwing.
import 'package:flutter_cloud_sync/flutter_cloud_sync.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/local/local_repository.dart';
import '../../providers.dart';
import '../system/logger_service.dart';

/// Shared ledger tx author tagging utility.
///
/// Usage scenarios:
/// - `markCreated`: Called after local new tx creation, writes createdByUserId + lastEditedByUserId
/// - `markEdited`: Called after local tx edit, writes only lastEditedByUserId (createdByUserId
///   maintains first-write-wins)
///
/// Local-First: Only reads the locally cached session userId, never triggers
/// network token refresh / silent login during the local transaction saving pipeline. Failures are swallowed and logged via logger.warning.
class TxAuthorService {
  TxAuthorService._();

  static String? _localUserId(BeeCountCloudProvider? cloud) {
    final auth = cloud?.auth;
    if (auth is BeeCountCloudAuthService) {
      return auth.currentUserId;
    }
    return null;
  }

  static Future<void> markCreated(WidgetRef ref, int txId) async =>
      _markImpl(ref, txId, isCreate: true);

  static Future<void> markEdited(WidgetRef ref, int txId) async =>
      _markImpl(ref, txId, isCreate: false);

  /// Container variant — used by service-layer / background paths (no WidgetRef).
  static Future<void> markCreatedC(ProviderContainer c, int txId) async =>
      _markImplC(c, txId, isCreate: true);

  static Future<void> markEditedC(ProviderContainer c, int txId) async =>
      _markImplC(c, txId, isCreate: false);

  static Future<void> _markImpl(
    WidgetRef ref,
    int txId, {
    required bool isCreate,
  }) async {
    try {
      final cloud = ref.read(beecountCloudProviderInstance).valueOrNull;
      final userId = _localUserId(cloud);
      if (userId == null || userId.isEmpty) return;
      final repo = ref.read(repositoryProvider);
      if (repo is! LocalRepository) return;
      await repo.markTxAuthor(
        txId: txId,
        userId: userId,
        isCreate: isCreate,
      );
    } catch (e, st) {
      logger.error('TxAuthorService',
          'markImpl failed txId=$txId isCreate=$isCreate', e, st);
    }
  }

  static Future<void> _markImplC(
    ProviderContainer c,
    int txId, {
    required bool isCreate,
  }) async {
    try {
      final cloud = c.read(beecountCloudProviderInstance).valueOrNull;
      final userId = _localUserId(cloud);
      if (userId == null || userId.isEmpty) return;
      final repo = c.read(repositoryProvider);
      if (repo is! LocalRepository) return;
      await repo.markTxAuthor(
        txId: txId,
        userId: userId,
        isCreate: isCreate,
      );
    } catch (e, st) {
      logger.error('TxAuthorService',
          'markImplC failed txId=$txId isCreate=$isCreate', e, st);
    }
  }
}

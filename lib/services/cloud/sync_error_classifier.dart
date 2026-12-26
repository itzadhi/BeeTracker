import 'dart:async';

/// Error classification for local-first sync batches.
enum SyncErrorKind {
  retryable,
  permanent,
}

class SyncBatchItemResult<T> {
  const SyncBatchItemResult({
    required this.item,
    required this.success,
    this.errorKind,
    this.reason,
  });

  final T item;
  final bool success;
  final SyncErrorKind? errorKind;
  final String? reason;
}

/// Classifies sync failures and bisects failing batches so one poison record
/// never blocks the rest of the queue.
class SyncErrorClassifier {
  SyncErrorClassifier._();

  static const Set<String> _permanentCodes = {
    '42501', // RLS / insufficient privilege
    '23505', // unique constraint
    '23503', // foreign key violation
    '22P02', // invalid input syntax
    '23514', // check constraint violation
    '23502', // not-null violation
  };

  static SyncErrorKind classify({String? code, required Object error}) {
    if (code != null && _permanentCodes.contains(code)) {
      return SyncErrorKind.permanent;
    }
    final msg = error.toString().toLowerCase();
    if (msg.contains('42501') ||
        msg.contains('23505') ||
        msg.contains('23503') ||
        msg.contains('22p02') ||
        msg.contains('violates row-level security')) {
      return SyncErrorKind.permanent;
    }
    return SyncErrorKind.retryable;
  }

  /// Applies [items] via [applyBatch]. If a multi-item batch fails, splits it
  /// recursively in half until any single poison item is quarantined while all
  /// valid items succeed.
  static Future<List<SyncBatchItemResult<T>>> applyWithBisect<T>({
    required List<T> items,
    required Future<void> Function(List<T> batch) applyBatch,
    String? Function(Object error)? extractCode,
  }) async {
    if (items.isEmpty) return const [];
    try {
      await applyBatch(items);
      return [
        for (final item in items)
          SyncBatchItemResult<T>(item: item, success: true),
      ];
    } catch (error) {
      if (items.length == 1) {
        final code = extractCode?.call(error);
        final kind = classify(code: code, error: error);
        return [
          SyncBatchItemResult<T>(
            item: items.first,
            success: false,
            errorKind: kind,
            reason: kind == SyncErrorKind.permanent
                ? 'Rejected by server (${code ?? 'validation'})'
                : 'Temporary network or server error',
          ),
        ];
      }
      final mid = items.length ~/ 2;
      final left = await applyWithBisect<T>(
        items: items.sublist(0, mid),
        applyBatch: applyBatch,
        extractCode: extractCode,
      );
      final right = await applyWithBisect<T>(
        items: items.sublist(mid),
        applyBatch: applyBatch,
        extractCode: extractCode,
      );
      return [...left, ...right];
    }
  }
}

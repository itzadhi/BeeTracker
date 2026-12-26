import 'package:beetracker/services/cloud/sync_error_classifier.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SyncErrorClassifier & bisect', () {
    test('classifies permanent Postgres codes vs retryable network errors', () {
      expect(
        SyncErrorClassifier.classify(code: '42501', error: 'Forbidden'),
        SyncErrorKind.permanent,
      );
      expect(
        SyncErrorClassifier.classify(code: '23505', error: 'duplicate key'),
        SyncErrorKind.permanent,
      );
      expect(
        SyncErrorClassifier.classify(code: '22P02', error: 'invalid syntax'),
        SyncErrorKind.permanent,
      );
      expect(
        SyncErrorClassifier.classify(code: '503', error: 'timeout'),
        SyncErrorKind.retryable,
      );
    });

    test('bisect isolates a single poison op without blocking valid records', () async {
      final succeeded = <int>[];
      final results = await SyncErrorClassifier.applyWithBisect<int>(
        items: [1, 2, 3, 4, 5, 6, 7],
        extractCode: (_) => '42501',
        applyBatch: (batch) async {
          if (batch.contains(5)) {
            throw Exception('42501 violates row-level security');
          }
          succeeded.addAll(batch);
        },
      );

      final failed = results.where((r) => !r.success).toList();
      expect(failed.length, 1);
      expect(failed.first.item, 5);
      expect(failed.first.errorKind, SyncErrorKind.permanent);
      expect(succeeded..sort(), [1, 2, 3, 4, 6, 7]);
    });
  });
}

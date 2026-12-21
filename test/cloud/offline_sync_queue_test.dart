import 'package:beetracker/cloud/offline_sync_queue.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('OfflineSyncQueue enqueues, retries, and clears on success', () async {
    await OfflineSyncQueue.enqueue(1);
    await OfflineSyncQueue.enqueue(2);
    expect(await OfflineSyncQueue.getPendingLedgerIds(), [1, 2]);

    final uploaded = <int>[];
    String? lastError;
    await OfflineSyncQueue.flush(
      uploadFn: (id) async => uploaded.add(id),
      onErrorChanged: (e) => lastError = e,
    );

    expect(uploaded, [1, 2]);
    expect(lastError, isNull);
    expect(await OfflineSyncQueue.getPendingLedgerIds(), isEmpty);
  });

  test('OfflineSyncQueue surfaces error and keeps failed ledger queued',
      () async {
    await OfflineSyncQueue.enqueue(7);
    String? lastError;
    int attempts = 0;

    await OfflineSyncQueue.flush(
      uploadFn: (_) async {
        attempts++;
        throw Exception('offline');
      },
      onErrorChanged: (e) => lastError = e,
    );

    expect(attempts, 3);
    expect(lastError, isNotNull);
    expect(await OfflineSyncQueue.getPendingLedgerIds(), [7]);
  });
}

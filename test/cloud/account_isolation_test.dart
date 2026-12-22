import 'package:beetracker/cloud/offline_sync_queue.dart';
import 'package:beetracker/data/db.dart';
import 'package:beetracker/providers/auth_state_machine.dart';
import 'package:beetracker/services/cloud/account_isolation_service.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Account A -> B -> A isolation wipes local SQLite and scopes offline queue',
      () async {
    SharedPreferences.setMockInitialValues({});
    final db = BeeDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    // 1. Account A logs in and adds a transaction + queues offline sync
    await AccountIsolationService.ensureIsolatedForUser(db, 'user-A');
    final ledgerA = await db.into(db.ledgers).insert(
          LedgersCompanion.insert(name: 'Personal A', currency: const drift.Value('INR')),
        );
    await db.into(db.transactions).insert(
          TransactionsCompanion.insert(
            ledgerId: ledgerA,
            type: 'expense',
            amount: 450,
            note: const drift.Value('Account A coffee'),
          ),
        );
    await OfflineSyncQueue.enqueue(ledgerA, userId: 'user-A');

    expect((await db.select(db.transactions).get()).length, 1);
    expect(await OfflineSyncQueue.getPendingLedgerIds(userId: 'user-A'), [ledgerA]);
    expect(await OfflineSyncQueue.getPendingLedgerIds(userId: 'user-B'), isEmpty);

    // 2. Account A logs out -> local SQLite & user-A queue are wiped
    await AccountIsolationService.clearLocalUserData(db, previousUserId: 'user-A');
    expect(await db.select(db.transactions).get(), isEmpty);
    expect(await db.select(db.ledgers).get(), isEmpty);
    expect(await OfflineSyncQueue.getPendingLedgerIds(userId: 'user-A'), isEmpty);

    // 3. Account B logs in -> sees zero of A's data
    await AccountIsolationService.ensureIsolatedForUser(db, 'user-B');
    expect(await db.select(db.transactions).get(), isEmpty);

    // 4. Even if Account A didn't log out cleanly and Account B takes over,
    // ensureIsolatedForUser wipes A's leftover local records before B syncs.
    await db.into(db.ledgers).insert(
          LedgersCompanion.insert(name: 'Ledger B', currency: const drift.Value('INR')),
        );
    await db.into(db.transactions).insert(
          TransactionsCompanion.insert(
            ledgerId: 1,
            type: 'income',
            amount: 999,
            note: const drift.Value('Account B salary'),
          ),
        );
    final switched = await AccountIsolationService.ensureIsolatedForUser(db, 'user-A');
    expect(switched, isTrue);
    expect(await db.select(db.transactions).get(), isEmpty);
  });

  test('AuthSessionMachine sessionId invalidates stale in-flight work on logout',
      () {
    final machine = AuthSessionMachine();
    expect(machine.state.phase, AuthPhase.signedOut);

    final sidA = machine.onAuthenticated(userId: 'user-A', email: 'a@test.com');
    expect(machine.state.phase, AuthPhase.loadingProfile);
    expect(machine.isSessionActive(sidA), isTrue);

    machine.setSyncing(sidA);
    expect(machine.state.phase, AuthPhase.syncing);

    // Logout begins -> sidA must immediately become inactive
    machine.beginSigningOut();
    expect(machine.state.phase, AuthPhase.signingOut);
    expect(machine.isSessionActive(sidA), isFalse);

    // Stale sync trying to mark ready with sidA is ignored
    machine.setReady(sidA);
    expect(machine.state.phase, AuthPhase.signingOut);

    machine.completeSignedOut();
    expect(machine.state.phase, AuthPhase.signedOut);
    expect(machine.state.userId, isNull);
  });
}

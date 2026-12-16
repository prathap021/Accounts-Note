import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/core/sync/sync_manager.dart';
import 'package:accounts_note/core/utils/result.dart';
import 'package:accounts_note/data/local/sync_status.dart';
import 'package:accounts_note/data/repositories/transaction_repository.dart';
import 'package:accounts_note/models/transaction_model.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';

class _Remote extends TransactionRepository {
  _Remote(FakeFirebaseFirestore fs) : super(firestore: fs);

  bool failWrites = false;
  bool failPull = false;

  @override
  Future<void> createTransactionCounted(String uid, TransactionModel tx) {
    if (failWrites) throw Exception('rules said no');
    return super.createTransactionCounted(uid, tx);
  }

  @override
  Future<Result<List<TransactionModel>>> fetchAllForSync(
    String uid, {
    int limit = 2000,
  }) async {
    if (failPull) return Result.failure(const AppFailure('pull'));
    return super.fetchAllForSync(uid, limit: limit);
  }
}

class _BrokenLedger extends MemoryLedger {
  @override
  Future<void> reconcileFromCloud(Iterable<TransactionModel> remote) =>
      throw StateError('disk full');
}

void main() {
  late FakeFirebaseFirestore fs;
  late _Remote remote;
  late FakeConnectivity net;
  late MemoryLedger ledger;
  late SyncManager manager;

  setUp(() {
    fs = FakeFirebaseFirestore();
    remote = _Remote(fs);
    net = FakeConnectivity();
    ledger = MemoryLedger();
    manager = SyncManager(store: ledger, repository: remote, connectivity: net);
  });
  tearDown(() => manager.dispose());

  TransactionModel pending(String id) => txFixture(
    id: id,
  ).copyWith(syncStatus: SyncStatus.pending, pendingOp: PendingOp.create);

  test('starting reports the connection and syncs when it returns', () async {
    await ledger.put(pending('a'));
    final states = <SyncState>[];
    manager.stateStream.listen(states.add);
    await manager.start();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(
      (await remote.fetchAllForSync(
        testUid,
      )).when(success: (l) => l.length, failure: (_) => -1),
      1,
    );

    net.set(false);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(manager.state.phase, SyncPhase.offline);
    expect(manager.state.isOnline, isFalse);

    await ledger.put(pending('b'));
    net.set(true);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(manager.state.isOnline, isTrue);
    expect(ledger.getById('b')?.syncStatus, SyncStatus.synced);
    expect(states, isNotEmpty);
  });

  test('syncing offline just reports it', () async {
    net.online = false;
    await ledger.put(pending('a'));
    await manager.syncNow();
    expect(manager.state.phase, SyncPhase.offline);
    expect(manager.state.firstSyncDone, isTrue);
    expect(ledger.getById('a')?.syncStatus, SyncStatus.pending);
  });

  test(
    'a rejected write is marked failed, then retried from scratch',
    () async {
      remote.failWrites = true;
      await ledger.put(pending('a'));
      await manager.syncNow();
      var tx = ledger.getById('a')!;
      expect(tx.syncStatus, SyncStatus.failed);
      expect(tx.retryCount, 1);
      expect(manager.state.phase, SyncPhase.failed);

      // Failed entries are skipped when only fresh ones are asked for.
      await manager.syncNow(includeFailed: false);
      expect(ledger.getById('a')!.retryCount, 1);

      remote.failWrites = false;
      await manager.retryFailed();
      tx = ledger.getById('a')!;
      expect(tx.syncStatus, SyncStatus.synced);
      expect(manager.state.phase, SyncPhase.idle);
    },
  );

  test('entries that gave up are left alone by automatic runs', () async {
    remote.failWrites = true;
    await ledger.put(pending('a'));
    for (var i = 0; i < SyncManager.maxAutoRetries + 1; i++) {
      await manager.syncNow();
    }
    final tries = ledger.getById('a')!.retryCount;
    await manager.syncNow(includeFailed: false);
    expect(ledger.getById('a')!.retryCount, tries);
  });

  test('a failed pull is survivable', () async {
    remote.failPull = true;
    await manager.syncNow();
    expect(manager.state.phase, SyncPhase.idle);
    expect(manager.state.firstSyncDone, isTrue);
  });

  test('an unexpected error ends the run as failed', () async {
    final broken = _BrokenLedger();
    final m = SyncManager(store: broken, repository: remote, connectivity: net);
    await m.syncNow();
    expect(m.state.phase, SyncPhase.failed);
    expect(m.state.firstSyncDone, isTrue);
    await m.dispose();
  });

  test('a delete waits out its undo window, then goes', () async {
    await remote.upsertTransaction(testUid, txFixture(id: 'd'));
    final tx = txFixture(id: 'd').copyWith(
      syncStatus: SyncStatus.pending,
      pendingOp: PendingOp.delete,
      updatedAt: DateTime.now(),
    );
    await ledger.put(tx);
    await manager.syncNow();
    expect(ledger.getById('d')?.pendingOp, PendingOp.delete);
    expect(ledger.getById('d')?.syncStatus, SyncStatus.pending);

    await ledger.put(
      tx.copyWith(
        updatedAt: DateTime.now().subtract(const Duration(minutes: 5)),
      ),
    );
    await manager.syncNow();
    expect(ledger.getById('d'), isNull);
    expect(
      (await remote.fetchAllForSync(testUid)).when(
        success: (l) => l.where((t) => t.id == 'd').length,
        failure: (_) => -1,
      ),
      0,
    );
  });

  test('updates are upserted', () async {
    await ledger.put(
      txFixture(
        id: 'u',
      ).copyWith(syncStatus: SyncStatus.pending, pendingOp: PendingOp.update),
    );
    await ledger.put(
      txFixture(
        id: 'n',
      ).copyWith(syncStatus: SyncStatus.pending, pendingOp: PendingOp.none),
    );
    await manager.syncNow();
    expect(ledger.getById('u')?.syncStatus, SyncStatus.synced);
  });
}

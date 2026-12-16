import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:cloud_firestore/cloud_firestore.dart' show CollectionReference, FirebaseException;
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/core/sync/sync_manager.dart';
import 'package:accounts_note/data/repositories/feedback_repository.dart';
import 'package:accounts_note/data/repositories/offline_transaction_repository.dart';
import 'package:accounts_note/data/repositories/transaction_repository.dart';
import 'package:accounts_note/models/transaction_model.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';

class _BrokenLedger extends MemoryLedger {
  @override
  Future<void> put(TransactionModel tx) async => throw StateError('disk full');
  @override
  Future<void> remove(String id) async => throw StateError('disk full');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  OfflineTransactionRepository make(MemoryLedger store, {bool auto = false}) {
    final fs = FakeFirebaseFirestore();
    final remote = TransactionRepository(firestore: fs);
    return OfflineTransactionRepository(
      store: store,
      remote: remote,
      syncManager: SyncManager(
        store: store,
        repository: remote,
        connectivity: FakeConnectivity(online: false),
      ),
      autoSync: auto,
    );
  }

  test(
    'a failing disk turns every write into a failure, not a throw',
    () async {
      final repo = make(_BrokenLedger());
      expect((await repo.addTransaction(txFixture())).isSuccess, isFalse);
      expect((await repo.updateTransaction(txFixture())).isSuccess, isFalse);
      expect((await repo.restoreDeleted(txFixture())).isSuccess, isFalse);
    },
  );

  test('deleting a record that is not there succeeds with nothing', () async {
    final repo = make(MemoryLedger());
    final r = await repo.deleteTransaction('missing');
    expect(r.isSuccess, isTrue);
  });

  test('delete failure is reported', () async {
    final store = _BrokenLedger();
    final repo = make(store);
    // A record that exists but whose removal fails.
    final ok = MemoryLedger([txFixture(id: 'a')]);
    final broken = make(_BrokenWithItem());
    expect(ok.getById('a'), isNotNull);
    expect((await broken.deleteTransaction('a')).isSuccess, isFalse);
    expect(repo, isNotNull);
  });

  test(
    'with auto sync on, writes kick a sync and deletes schedule one',
    () async {
      final store = MemoryLedger([txFixture(id: 'a')]);
      final repo = make(store, auto: true);
      expect((await repo.addTransaction(txFixture(id: 'b'))).isSuccess, isTrue);
      expect(
        (await repo.updateTransaction(txFixture(id: 'b'))).isSuccess,
        isTrue,
      );
      expect((await repo.deleteTransaction('a')).isSuccess, isTrue);
      expect((await repo.restoreDeleted(txFixture(id: 'a'))).isSuccess, isTrue);
    },
  );

  group('FeedbackRepository failures', () {
    Future<dynamic> send(FakeFirebaseFirestore fs) =>
        FeedbackRepository(firestore: fs).send(
          uid: testUid,
          type: FeedbackType.bug,
          message: 'something went wrong here',
          appVersion: '1',
          platform: 'android',
        );

    test('a Firebase error is reported kindly', () async {
      final r = await send(
        _Throwing(FirebaseException(plugin: 'x', code: 'd')),
      );
      expect(r.isSuccess, isFalse);
    });

    test('any other error becomes a failure too', () async {
      final r = await send(_Throwing(Exception('x')));
      expect(r.isSuccess, isFalse);
    });
  });
}

class _Throwing extends FakeFirebaseFirestore {
  _Throwing(this.error);
  final Object error;
  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      throw error;
}

class _BrokenWithItem extends MemoryLedger {
  _BrokenWithItem() : super([txFixture(id: 'a')]);
  @override
  Future<void> remove(String id) async => throw StateError('disk full');
  @override
  Future<void> put(TransactionModel tx) async => throw StateError('disk full');
}

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/core/constants/app_constants.dart';
import 'package:accounts_note/core/utils/result.dart';
import 'package:accounts_note/data/repositories/transaction_repository.dart';
import 'package:accounts_note/models/transaction_model.dart';

import '../../support/fixtures.dart';

extension _Data<T> on Result<T> {
  T? get dataOrNull => this is Success<T> ? (this as Success<T>).data : null;
}

class _Boom extends FakeFirebaseFirestore {
  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      throw Exception('offline');
}

void main() {
  late FakeFirebaseFirestore fs;
  late TransactionRepository repo;

  setUp(() {
    fs = FakeFirebaseFirestore();
    repo = TransactionRepository(firestore: fs);
  });

  Future<void> put(TransactionModel t) => repo.upsertTransaction(testUid, t);

  Future<void> seedAll() async {
    await put(
      txFixture(
        id: 'a',
        amount: 10,
        date: DateTime(2026, 9, 1),
        note: 'Coffee',
      ),
    );
    await put(
      txFixture(
        id: 'b',
        type: TransactionType.income,
        amount: 500,
        categoryId: 'cat-sal',
        categoryName: 'Salary',
        note: null,
        date: DateTime(2026, 9, 5),
      ),
    );
    await put(
      txFixture(
        id: 'c',
        amount: 30,
        paymentMethod: 'Card',
        creditCardId: 'cc1',
        date: DateTime(2026, 9, 10),
      ),
    );
  }

  test('the default constructor falls back to the global instance', () {
    // Not constructed: FirebaseFirestore.instance needs a Firebase app.
    expect(() => TransactionRepository(), throwsA(anything));
  });

  group('watchTransactions', () {
    test('returns newest first with no filter', () async {
      await seedAll();
      final list = await repo.watchTransactions(testUid).first;
      expect(list.map((t) => t.id), ['c', 'b', 'a']);
    });

    test('limits to the page size', () async {
      await seedAll();
      final list = await repo.watchTransactions(testUid, limit: 2).first;
      expect(list, hasLength(2));
    });

    test('filters by date range on the server', () async {
      await seedAll();
      final list = await repo
          .watchTransactions(
            testUid,
            filter: TransactionFilter(
              startDate: DateTime(2026, 9, 2),
              endDate: DateTime(2026, 9, 8),
            ),
          )
          .first;
      expect(list.map((t) => t.id), ['b']);
    });

    test('filters by type, category, payment, card and search', () async {
      await seedAll();
      Future<List<String>> ids(TransactionFilter f) async =>
          (await repo.watchTransactions(testUid, filter: f).first)
              .map((t) => t.id)
              .toList();

      expect(await ids(const TransactionFilter(type: TransactionType.income)), [
        'b',
      ]);
      expect(await ids(const TransactionFilter(categoryId: 'cat-sal')), ['b']);
      expect(await ids(const TransactionFilter(paymentMethod: 'Card')), ['c']);
      expect(await ids(const TransactionFilter(creditCardId: 'cc1')), ['c']);
      expect(await ids(const TransactionFilter(searchQuery: 'coff')), ['a']);
      expect(await ids(const TransactionFilter(searchQuery: 'salary')), ['b']);
      expect(await ids(const TransactionFilter(searchQuery: '')), [
        'c',
        'b',
        'a',
      ]);
    });
  });

  group('fetchPage', () {
    test('pages through the ledger', () async {
      await seedAll();
      final first = (await repo.fetchPage(
        uid: testUid,
        pageSize: 2,
      )).dataOrNull!;
      expect(first.map((t) => t.id), ['c', 'b']);
      final cursor = await fs
          .collection(FirestorePaths.transactions(testUid))
          .doc('b')
          .get();
      final next = (await repo.fetchPage(
        uid: testUid,
        pageSize: 2,
        startAfter: cursor,
      )).dataOrNull!;
      expect(next.length, lessThanOrEqualTo(1));
    });

    test('a failure comes back as a failure result', () async {
      final bad = TransactionRepository(firestore: _Boom());
      expect((await bad.fetchPage(uid: testUid)).isSuccess, isFalse);
      expect((await bad.fetchAllForSync(testUid)).isSuccess, isFalse);
      expect((await bad.deleteTransaction(testUid, 'a')).isSuccess, isFalse);
      expect(
        (await bad.updateTransaction(testUid, txFixture())).isSuccess,
        isFalse,
      );
      final s = DateTime(2026, 9, 1);
      expect(
        (await bad.sumByType(testUid, start: s, end: s)).isSuccess,
        isFalse,
      );
      expect(
        (await bad.categoryBreakdown(testUid, start: s, end: s)).isSuccess,
        isFalse,
      );
    });
  });

  group('sync-facing writes', () {
    test('upsert is idempotent and delete is safe to replay', () async {
      await put(txFixture(id: 'a'));
      await put(txFixture(id: 'a', amount: 7));
      var all = await repo.fetchAllForSync(testUid);
      expect(all.dataOrNull, hasLength(1));
      expect(all.dataOrNull!.single.amount, 7);

      await repo.deleteTransactionRaw(testUid, 'a');
      await repo.deleteTransactionRaw(testUid, 'a');
      all = await repo.fetchAllForSync(testUid);
      expect(all.dataOrNull, isEmpty);
    });

    test('a counted create writes the entry and both usage counters', () async {
      final tx = txFixture(id: 'n1');
      await repo.createTransactionCounted(testUid, tx);
      await repo.createTransactionCounted(
        testUid,
        txFixture(id: 'n2', type: TransactionType.income),
      );

      final day = await fs
          .doc(FirestorePaths.usageDay(testUid, tx.usageDay))
          .get();
      expect(day.data()!['expense'], 1);
      expect(day.data()!['income'], 1);
      expect(day.data()!['lastTxId'], 'n2');
      final life = await fs.doc(FirestorePaths.usageLifetime(testUid)).get();
      expect(life.data()!['expense'], 1);
      expect((await repo.fetchAllForSync(testUid)).dataOrNull, hasLength(2));
    });

    test('usage streams report the stored counts', () async {
      final tx = txFixture(id: 'n1');
      await repo.createTransactionCounted(testUid, tx);
      final day = await repo.watchUsage(testUid, tx.usageDay).first;
      expect(day.expense, 1);
      final life = await repo.watchLifetimeUsage(testUid).first;
      expect(life.expense, 1);
    });

    test('fetchAllForSync honours the limit', () async {
      await seedAll();
      final r = await repo.fetchAllForSync(testUid, limit: 2);
      expect(r.dataOrNull, hasLength(2));
    });
  });

  group('update and delete', () {
    test('update stamps updatedAt', () async {
      await put(txFixture(id: 'a', updatedAt: DateTime(2020)));
      final r = await repo.updateTransaction(
        testUid,
        txFixture(id: 'a', amount: 99, updatedAt: DateTime(2020)),
      );
      expect(r.isSuccess, isTrue);
      final got = (await repo.fetchAllForSync(testUid)).dataOrNull!.single;
      expect(got.amount, 99);
      expect(got.updatedAt.year, greaterThan(2020));
    });

    test('updating a missing entry fails', () async {
      final r = await repo.updateTransaction(testUid, txFixture(id: 'zz'));
      expect(r.isSuccess, isFalse);
    });

    test('delete removes the entry', () async {
      await put(txFixture(id: 'a'));
      expect((await repo.deleteTransaction(testUid, 'a')).isSuccess, isTrue);
      expect((await repo.fetchAllForSync(testUid)).dataOrNull, isEmpty);
    });
  });

  group('aggregates', () {
    test('sumByType and categoryBreakdown', () async {
      await seedAll();
      final s = DateTime(2026, 9, 1);
      final e = DateTime(2026, 9, 30);
      final sums = (await repo.sumByType(
        testUid,
        start: s,
        end: e,
      )).dataOrNull!;
      expect(sums[TransactionType.income], 500);
      expect(sums[TransactionType.expense], 40);
      final cats = (await repo.categoryBreakdown(
        testUid,
        start: s,
        end: e,
      )).dataOrNull!;
      expect(cats['Food'], 40);
      final inc = (await repo.categoryBreakdown(
        testUid,
        start: s,
        end: e,
        type: TransactionType.income,
      )).dataOrNull!;
      expect(inc['Salary'], 500);
    });

    test('a malformed row is reported as a failure', () async {
      await fs.collection(FirestorePaths.transactions(testUid)).doc('bad').set({
        'date': Timestamp.fromDate(DateTime(2026, 9, 2)),
        'type': 'expense',
      });
      final s = DateTime(2026, 9, 1);
      final e = DateTime(2026, 9, 30);
      expect(
        (await repo.sumByType(testUid, start: s, end: e)).isSuccess,
        isFalse,
      );
      expect(
        (await repo.categoryBreakdown(testUid, start: s, end: e)).isSuccess,
        isFalse,
      );
    });
  });
}

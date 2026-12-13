import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:accounts_note/data/local/transaction_local_store.dart';

import '../../support/fixtures.dart';

/// The ledger on the phone is encrypted: income, expenses, notes and
/// categories never sit on disk in the clear.
void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('hive_enc_test');
    Hive.init(dir.path);
  });

  tearDown(() async {
    await Hive.close();
    if (dir.existsSync()) await dir.delete(recursive: true);
  });

  /// Every byte Hive has written for this user, as text.
  String onDisk() => [
    for (final f in dir.listSync().whereType<File>())
      String.fromCharCodes(f.readAsBytesSync()),
  ].join();

  test('nothing in the file on disk can be read without the key', () async {
    final store = TransactionLocalStore(key: testLedgerKey);
    await store.open(testUid);
    await store.put(
      txFixture(id: 'salary', note: 'Salary from Infosys', categoryName: 'Payroll'),
    );
    await store.close();

    final raw = onDisk();
    expect(raw, isNotEmpty);
    expect(raw.contains('Salary from Infosys'), isFalse);
    expect(raw.contains('Payroll'), isFalse);

    final again = TransactionLocalStore(key: testLedgerKey);
    await again.open(testUid);
    expect(again.getById('salary')?.note, 'Salary from Infosys');
    await again.close();
  });

  test('an unencrypted ledger from an earlier build is moved in, then deleted',
      () async {
    // What an earlier build left: a plain box, readable by anyone.
    final legacy = await Hive.openBox<Map>(
      TransactionLocalStore.legacyBoxNameFor(testUid),
    );
    await legacy.put('old-1', txFixture(id: 'old-1', note: 'Rent').toLocalMap());
    await legacy.put('old-2', txFixture(id: 'old-2', note: 'Fuel').toLocalMap());
    await legacy.close();
    expect(onDisk().contains('Rent'), isTrue);

    final store = TransactionLocalStore(key: testLedgerKey);
    await store.open(testUid);
    expect({for (final t in store.getAll()) t.id}, {'old-1', 'old-2'});
    await store.close();

    expect(
      await Hive.boxExists(TransactionLocalStore.legacyBoxNameFor(testUid)),
      isFalse,
    );
    expect(onDisk().contains('Rent'), isFalse);
  });

  test('a half-finished move does not overwrite newer entries', () async {
    final store = TransactionLocalStore(key: testLedgerKey);
    await store.open(testUid);
    await store.put(txFixture(id: 'same', note: 'edited since'));
    await store.close();
    final legacy = await Hive.openBox<Map>(
      TransactionLocalStore.legacyBoxNameFor(testUid),
    );
    await legacy.put('same', txFixture(id: 'same', note: 'old').toLocalMap());
    await legacy.close();

    await store.open(testUid);
    expect(store.getById('same')?.note, 'edited since');
    await store.close();
  });

  test('with a different key the ledger still opens, empty, to download again',
      () async {
    final store = TransactionLocalStore(key: testLedgerKey);
    await store.open(testUid);
    await store.put(txFixture(id: 'a', note: 'Lunch'));
    await store.close();

    final other = TransactionLocalStore(key: const FixedLedgerKey(9));
    await other.open(testUid);
    expect(other.getById('a'), isNull);
    expect(other.isOpen, isTrue);
    await other.close();
  });
}

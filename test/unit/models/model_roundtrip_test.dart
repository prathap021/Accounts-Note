import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/core/constants/app_constants.dart';
import 'package:accounts_note/data/local/local_ledger_key.dart';
import 'package:accounts_note/data/local/sync_status.dart';
import 'package:accounts_note/models/account_model.dart';
import 'package:accounts_note/models/app_user_model.dart';
import 'package:accounts_note/models/recurring_rule.dart';
import 'package:accounts_note/models/transaction_model.dart';

import '../../support/fixtures.dart';

/// Writes [map] to Firestore and reads the document back, the way the
/// repositories do.
Future<DocumentSnapshot<Map<String, dynamic>>> _doc(
  Map<String, dynamic> map, {
  String id = 'x',
}) async {
  final fs = FakeFirebaseFirestore();
  await fs.doc('c/$id').set(map);
  return fs.doc('c/$id').get();
}

void main() {
  group('TransactionModel', () {
    test('round-trips through Firestore', () async {
      final tx = txFixture(
        id: 'x',
        note: 'n',
      ).copyWith(accountId: 'a1', accountName: 'Wallet', hasReceipt: true);
      final back = TransactionModel.fromDoc(await _doc(tx.toMap()));
      expect(back.id, 'x');
      expect(back.amount, tx.amount);
      expect(back.accountName, 'Wallet');
      expect(back.hasReceipt, isTrue);
      expect(back.syncStatus, SyncStatus.synced);
      expect(back.isOnCard, isFalse);
      expect(back.isCash, isTrue);
    });

    test('a sparse document gets defaults', () async {
      final doc = await _doc({
        'amount': 5,
        'date': Timestamp.fromDate(DateTime(2026, 1, 1)),
        'type': 'nonsense',
      });
      final t = TransactionModel.fromDoc(doc);
      expect(t.type, TransactionType.expense);
      expect(t.categoryName, 'Other');
      expect(t.categoryId, '');
      expect(t.hasReceipt, isFalse);
      expect(t.isRecurring, isFalse);
    });

    test('equality looks at the fields', () {
      expect(txFixture(), txFixture());
      expect(txFixture(), isNot(txFixture(amount: 1)));
      expect(txFixture().props, isNotEmpty);
    });
  });

  group('AccountModel and TransferModel', () {
    final acct = AccountModel(
      id: 'a',
      name: 'Wallet',
      kind: AccountKind.cash,
      openingBalance: 10,
      createdAt: DateTime(2026, 1, 1),
    );

    test('accounts round-trip and copy', () async {
      final back = AccountModel.fromDoc(await _doc(acct.toMap(), id: 'a'));
      expect(back, acct);
      expect(acct.copyWith(name: 'Bank', id: 'b').name, 'Bank');
      expect(acct.copyWith(kind: AccountKind.bank).kind, AccountKind.bank);
      expect(acct.copyWith(openingBalance: 5).openingBalance, 5);
      expect(AccountKind.fromName('nope'), AccountKind.bank);
      expect(AccountKind.fromName('cash'), AccountKind.cash);
      expect(acct.props, hasLength(5));
    });

    test('an account document missing fields still reads', () async {
      final a = AccountModel.fromDoc(await _doc({'name': 'N'}));
      expect(a.kind, AccountKind.bank);
      expect(a.openingBalance, 0);
    });

    test('transfers round-trip', () async {
      final t = TransferModel(
        id: 't',
        fromAccountId: 'a',
        toAccountId: 'b',
        fromAccountName: 'A',
        toAccountName: 'B',
        amount: 50,
        date: DateTime(2026, 2, 3),
        note: 'cash out',
        createdAt: DateTime(2026, 2, 3),
      );
      final back = TransferModel.fromDoc(await _doc(t.toMap(), id: 't'));
      expect(back, t);
      expect(t.withId('z').id, 'z');
      expect(t.props, hasLength(8));
      final sparse = TransferModel.fromDoc(await _doc({}));
      expect(sparse.fromAccountName, 'Account');
      expect(sparse.amount, 0);
    });
  });

  group('AppUserModel', () {
    test('reads a profile and defaults the rest', () async {
      final u = AppUserModel.fromDoc(
        await _doc({
          'email': 'a@b.co',
          'displayName': 'Asha',
          'currency': 'USD',
          'financialMonthStartDay': 5,
        }, id: 'u1'),
      );
      expect(u.uid, 'u1');
      expect(u.currency, 'USD');
      expect(u.themeMode, 'system');
      expect(u.financialMonthStartDay, 5);

      final empty = AppUserModel.fromDoc(await _doc({}, id: 'u2'));
      expect(empty.currency, 'INR');
      expect(empty.financialMonthStartDay, 1);
    });

    test('serialises without subscription fields and copies', () {
      final u = AppUserModel(uid: 'u', createdAt: DateTime(2026));
      final map = u.toMap();
      expect(map.containsKey('subscription'), isFalse);
      expect(map['currency'], 'INR');
      final c = u.copyWith(
        displayName: 'N',
        photoUrl: 'p',
        currency: 'USD',
        themeMode: 'dark',
        financialMonthStartDay: 3,
      );
      expect(c.displayName, 'N');
      expect(c.photoUrl, 'p');
      expect(c.themeMode, 'dark');
      expect(c.financialMonthStartDay, 3);
      expect(c.uid, 'u');
      expect(u.props, isNotEmpty);
    });
  });

  group('RecurringRule', () {
    RecurringRule rule({RecurrenceFrequency f = RecurrenceFrequency.monthly}) =>
        RecurringRule(
          id: 'r1',
          type: TransactionType.expense,
          amount: 100,
          categoryId: 'c',
          categoryName: 'Rent',
          frequency: f,
          startDate: DateTime(2026, 1, 31, 9),
          createdAt: DateTime(2026, 1, 1),
          note: 'n',
          paymentMethod: 'Cash',
          accountId: 'a',
          accountName: 'Wallet',
        );

    test('round-trips through Firestore', () async {
      for (final f in RecurrenceFrequency.values) {
        final r = rule(f: f);
        final back = RecurringRule.fromDoc(await _doc(r.toMap(), id: 'r1'));
        expect(back.frequency, f);
        expect(back.id, 'r1');
        expect(back.accountName, 'Wallet');
        expect(back.active, isTrue);
        expect(back.props, isNotEmpty);
        expect(f.label, isNotEmpty);
      }
    });

    test('a sparse document gets defaults', () async {
      final r = RecurringRule.fromDoc(
        await _doc({'amount': 5, 'type': 'bogus', 'frequency': 'bogus'}),
      );
      expect(r.type, TransactionType.expense);
      expect(r.frequency, RecurrenceFrequency.monthly);
      expect(r.categoryName, 'Other');
      expect(r.endDate, isNull);
      expect(r.lastGenerated, isNull);
    });

    test('labels', () {
      expect(RecurrenceFrequency.daily.label, 'Daily');
      expect(RecurrenceFrequency.weekly.label, 'Weekly');
      expect(RecurrenceFrequency.monthly.label, 'Monthly');
      expect(RecurrenceFrequency.yearly.label, 'Yearly');
    });
  });

  group('FirestorePaths and external links', () {
    test('every path is under the user', () {
      for (final p in [
        FirestorePaths.transactions('u'),
        FirestorePaths.transaction('u', 't'),
        FirestorePaths.categories('u'),
        FirestorePaths.category('u', 'c'),
        FirestorePaths.budgets('u'),
        FirestorePaths.budget('u', 'b'),
        FirestorePaths.creditCards('u'),
        FirestorePaths.accounts('u'),
        FirestorePaths.transfers('u'),
        FirestorePaths.usageDay('u', 'd'),
        FirestorePaths.usageLifetime('u'),
        FirestorePaths.settings('u'),
        FirestorePaths.recurring('u'),
      ]) {
        expect(p, startsWith('users/u/'));
      }
    });
  });

  group('AppLinks', () {
    test('store and subscription links', () {
      expect(AppLinks.storePage(ios: false), contains(AppLinks.androidPackage));
      expect(
        AppLinks.storePage(ios: true),
        startsWith('https://apps.apple.com'),
      );
      expect(
        AppLinks.manageSubscription(platform: 'ios'),
        startsWith('https://apps.apple.com'),
      );
      expect(
        AppLinks.manageSubscription(platform: 'android'),
        isNot(contains('sku=')),
      );
      expect(
        AppLinks.manageSubscription(platform: 'android', productId: 'p'),
        contains('sku=p'),
      );
    });
  });

  group('SecureLocalLedgerKey', () {
    final store = <String, String>{};
    const channel = MethodChannel(
      'plugins.it_nomads.com/flutter_secure_storage',
    );

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      store.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            final args = (call.arguments as Map).cast<String, dynamic>();
            switch (call.method) {
              case 'read':
                return store[args['key']];
              case 'write':
                store[args['key'] as String] = args['value'] as String;
                return null;
            }
            return null;
          });
    });

    test('creates a 256-bit key once, then reuses it', () async {
      final a = await SecureLocalLedgerKey().load();
      expect(a, hasLength(32));
      expect(store, isNotEmpty);
      final b = await SecureLocalLedgerKey().load();
      expect(b, a);
    });

    test('an unusable stored key is replaced', () async {
      store['local_ledger_key_v1'] = '!!not base64!!';
      final key = await SecureLocalLedgerKey().load();
      expect(key, hasLength(32));
    });
  });
}

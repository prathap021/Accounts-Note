import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:accounts_note/core/constants/app_constants.dart';
import 'package:accounts_note/core/sync/sync_manager.dart';
import 'package:accounts_note/data/repositories/feedback_repository.dart';
import 'package:accounts_note/data/repositories/transaction_repository.dart';
import 'package:accounts_note/models/account_model.dart';
import 'package:accounts_note/providers/account_provider.dart';
import 'package:accounts_note/providers/auth_provider.dart';
import 'package:accounts_note/providers/category_provider.dart';
import 'package:accounts_note/providers/feedback_provider.dart';
import 'package:accounts_note/providers/settings_provider.dart';
import 'package:accounts_note/providers/sync_provider.dart';
import 'package:accounts_note/providers/transaction_provider.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';

Future<(AppHarness, ProviderContainer)> _container({
  List<Override> extra = const [],
  String? uid = testUid,
}) async {
  final h = await AppHarness.create();
  final c = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      ...h.overridesFor(uid: uid),
      ...extra,
    ],
  );
  addTearDown(c.dispose);
  return (h, c);
}

void main() {
  group('transaction actions', () {
    test('add, update, delete and undo go through the local ledger', () async {
      final (h, c) = await _container();
      final actions = c.read(transactionActionsProvider.notifier);

      expect(await actions.addTransaction(txFixture(id: 'a')), isTrue);
      expect(h.ledger.getAll().map((t) => t.id), contains('a'));

      expect(
        await actions.updateTransaction(txFixture(id: 'a', amount: 7)),
        isTrue,
      );
      final deleted = await actions.deleteTransaction('a');
      expect(deleted, isNotNull);
      expect(await actions.undoDelete(deleted!), isTrue);
      expect(await actions.deleteTransaction('missing'), isNull);
    });

    test('signed out, nothing is written', () async {
      final (_, c) = await _container(uid: null);
      final actions = c.read(transactionActionsProvider.notifier);
      expect(await actions.addTransaction(txFixture()), isFalse);
      expect(await actions.updateTransaction(txFixture()), isFalse);
      expect(await actions.deleteTransaction('a'), isNull);
    });
  });

  group('category actions', () {
    test('add, update and remove with entries moved to Other', () async {
      final (h, c) = await _container();
      final actions = c.read(categoryActionsProvider.notifier);
      final cat = categoryFixture(id: 'c1', name: 'Snacks');

      await seed(h, FirestorePaths.categories(testUid), {
        'c1': categoryFixture(id: 'c1', name: 'Snacks').toMap(),
      });
      expect(
        await actions.addCategory(categoryFixture(id: 'n', name: 'New')),
        isTrue,
      );
      expect(
        await actions.updateCategory(categoryFixture(id: 'c1', name: 'Snacks')),
        isTrue,
      );

      await c
          .read(transactionActionsProvider.notifier)
          .addTransaction(txFixture(id: 't1', categoryId: 'c1'));
      expect(await actions.removeCategory(cat), 1);
      expect(
        h.ledger.getAll().firstWhere((t) => t.id == 't1').categoryName,
        'Other',
      );

      // An unused category simply goes.
      await seed(h, FirestorePaths.categories(testUid), {
        'c2': categoryFixture(id: 'c2', name: 'Spare').toMap(),
      });
      expect(
        await actions.removeCategory(categoryFixture(id: 'c2', name: 'Spare')),
        0,
      );
    });

    test(
      'the fallback category cannot be removed, nor anything signed out',
      () async {
        final (_, c) = await _container();
        final actions = c.read(categoryActionsProvider.notifier);
        final other = categoryFixture(id: 'o', name: 'Other');
        expect(CategoryActionsNotifier.isFallback(other), isTrue);
        expect(await actions.removeCategory(other), isNull);

        final (_, out) = await _container(uid: null);
        final a = out.read(categoryActionsProvider.notifier);
        expect(await a.addCategory(categoryFixture()), isFalse);
        expect(await a.updateCategory(categoryFixture()), isFalse);
        expect(await a.removeCategory(categoryFixture()), isNull);
      },
    );

    test('type filtering of the category stream', () async {
      final (h, c) = await _container();
      await seed(h, categoriesPath, {
        'e': categoryFixture(id: 'e', name: 'Food').toMap(),
        'i': categoryFixture(
          id: 'i',
          name: 'Pay',
          type: TransactionType.income,
        ).toMap(),
      });
      c.listen(allCategoriesStreamProvider, (_, _) {});
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final income = c.read(categoriesStreamProvider(TransactionType.income));
      expect(income.asData!.value.map((e) => e.id), ['i']);
      expect(c.read(categoryLookupProvider).keys, containsAll(['e', 'i']));
    });
  });

  group('account actions', () {
    test('accounts and transfers are written and balanced', () async {
      final (_, c) = await _container();
      final a = c.read(accountActionsProvider.notifier);
      final wallet = AccountModel(
        id: '',
        name: 'Wallet',
        kind: AccountKind.cash,
        openingBalance: 10,
        createdAt: fixedNow,
      );
      final saved = await a.addAccount(wallet);
      expect(saved, isNotNull);
      await a.rememberLast(saved!.id);
      await a.rememberLast(null);
      expect(
        await a.addTransfer(
          TransferModel(
            id: '',
            fromAccountId: saved.id,
            toAccountId: 'x',
            fromAccountName: 'Wallet',
            toAccountName: 'X',
            amount: 5,
            date: fixedNow,
            createdAt: fixedNow,
          ),
        ),
        isNotNull,
      );
    });

    test('signed out, nothing happens', () async {
      final (_, c) = await _container(uid: null);
      final a = c.read(accountActionsProvider.notifier);
      expect(await a.deleteTransfer('t'), isFalse);
    });
  });

  group('feedback sender', () {
    setUp(
      () => PackageInfo.setMockInitialValues(
        appName: 'a',
        packageName: 'p',
        version: '1.2.3',
        buildNumber: '4',
        buildSignature: '',
      ),
    );

    test('refuses when signed out', () async {
      final (_, c) = await _container(uid: null);
      final r = await c.read(feedbackSenderProvider)(
        type: FeedbackType.idea,
        message: 'hello there',
        includeEmail: false,
      );
      expect(r.isSuccess, isFalse);
    });

    test('sends with the version and, on request, the email', () async {
      final fs = FakeFirebaseFirestore();
      final (_, c) = await _container(
        extra: [
          feedbackRepositoryProvider.overrideWithValue(
            FeedbackRepository(firestore: fs),
          ),
          authStateProvider.overrideWith(
            (ref) => Stream.value(FakeAuthUser(email: 'a@b.co')),
          ),
        ],
      );
      c.listen(authStateProvider, (_, _) {});
      await Future<void>.delayed(Duration.zero);
      final send = c.read(feedbackSenderProvider);
      final r = await send(
        type: FeedbackType.idea,
        message: 'hello there',
        includeEmail: true,
      );
      expect(r.isSuccess, isTrue);
      final docs = (await fs.collection('feedback').get()).docs;
      expect(docs.single['appVersion'], '1.2.3+4');
      expect(docs.single['email'], 'a@b.co');
      await send(
        type: FeedbackType.idea,
        message: 'second message',
        includeEmail: false,
      );
      expect(
        (await fs.collection('feedback').get()).docs.last.data().containsKey(
          'email',
        ),
        isFalse,
      );
    });
  });

  group('sync providers', () {
    test('the real providers build, with the usage store shared', () async {
      final h = await AppHarness.create();
      final c = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(h.prefs),
          transactionRepositoryProvider.overrideWithValue(
            TransactionRepository(firestore: h.firestore),
          ),
          currentUidProvider.overrideWithValue(null),
        ],
      );
      addTearDown(c.dispose);
      expect(c.read(transactionLocalStoreProvider), isNotNull);
      expect(c.read(dailyUsageStoreProvider), isNotNull);
      expect(c.read(syncManagerProvider), isA<SyncManager>());
      expect(c.read(offlineTransactionRepositoryProvider), isNotNull);
      expect(c.read(currentSyncStateProvider), isA<SyncState>());
      c.listen(syncStateProvider, (_, _) {});
      await Future<void>.delayed(Duration.zero);
      expect(c.read(currentSyncStateProvider), isA<SyncState>());
    });
  });
}

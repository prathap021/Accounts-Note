import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/core/constants/app_constants.dart';
import 'package:accounts_note/core/utils/result.dart';
import 'package:accounts_note/data/repositories/category_repository.dart';
import 'package:accounts_note/data/repositories/offline_transaction_repository.dart';
import 'package:accounts_note/features/credit_cards/card_settlement_sheet.dart';
import 'package:accounts_note/models/category_model.dart';
import 'package:accounts_note/models/subscription_plan.dart';
import 'package:accounts_note/models/transaction_model.dart';
import 'package:accounts_note/providers/account_provider.dart';
import 'package:accounts_note/providers/category_provider.dart';
import 'package:accounts_note/providers/transaction_provider.dart';
import 'package:accounts_note/providers/subscription_provider.dart';
import 'package:accounts_note/providers/sync_provider.dart';

import '../support/app_harness.dart';
import '../support/fixtures.dart';

class _NoCategories extends CategoryRepository {
  _NoCategories(AppHarness h) : super(firestore: h.firestore);
  @override
  Future<Result<CategoryModel>> addCategory(
    String uid,
    CategoryModel c,
  ) async => Result.failure(const AppFailure('nope'));
}

class _Blocked extends EntryLimitChecker {
  _Blocked(super.ref);
  @override
  Future<EntryLimitReached?> check(TransactionType type) async =>
      EntryLimitReached(type: type, plan: SubscriptionPlan.free, limit: 30);
}

class _FailingRepo extends OfflineTransactionRepository {
  _FailingRepo(OfflineTransactionRepository r)
    : super(store: r.store, remote: r.remote, syncManager: r.syncManager);
  @override
  Future<Result<TransactionModel>> addTransaction(TransactionModel tx) async =>
      Result.failure(const AppFailure('Disk is full.'));
}

final _card = creditCardFixture();

Future<AppHarness> _harness({
  double charged = 1000,
  List<CategoryModel> categories = const [],
  bool accounts = true,
}) async {
  final h = await AppHarness.create(
    ledger: [
      if (charged > 0)
        cardTxFixture(_card, id: 'c1', amount: charged, date: DateTime.now()),
    ],
  );
  await seed(h, cardsPath, {_card.id: _card.toMap()});
  await seed(h, categoriesPath, {for (final c in categories) c.id: c.toMap()});
  if (accounts) {
    await h.addDoc(FirestorePaths.accounts(testUid), 'cash', {
      'name': 'Wallet',
      'kind': 'cash',
      'openingBalance': 5000.0,
      'createdAt': DateTime(2026, 1, 1),
    });
    await h.addDoc(FirestorePaths.accounts(testUid), 'upi', {
      'name': 'GPay',
      'kind': 'upi',
      'openingBalance': 0.0,
      'createdAt': DateTime(2026, 1, 2),
    });
  }
  return h;
}

/// Opens the sheet from a stub screen and returns what it completed with.
Future<void> _open(
  WidgetTester tester,
  AppHarness h, {
  List<Override> extra = const [],
  ValueChanged<bool?>? onResult,
}) async {
  final container = await h.pump(
    tester,
    Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: FilledButton(
            onPressed: () async {
              final r = await showCardSettlementSheet(context, _card);
              onResult?.call(r);
            },
            child: const Text('Open sheet'),
          ),
        ),
      ),
    ),
    extra: extra,
  );
  // Other screens keep these warm in the app; do the same here.
  for (final p in [
    allTransactionsStreamProvider,
    accountsStreamProvider,
    allCategoriesStreamProvider,
  ]) {
    container.listen(p, (_, _) {});
  }
  await tester.pump(const Duration(seconds: 1));
  await tester.tap(find.text('Open sheet'));
  await tester.pumpAndSettle();
}

void main() {
  test('finds the user\'s own card-bill category', () {
    CategoryModel mk(String name, TransactionType t) =>
        categoryFixture(id: name, name: name, type: t);
    expect(cardBillCategoryIn([mk('Food', TransactionType.expense)]), isNull);
    expect(
      cardBillCategoryIn([
        mk('Credit Card', TransactionType.expense),
        mk('credit card bill', TransactionType.expense),
      ])!.name,
      'credit card bill',
    );
    expect(
      cardBillCategoryIn([mk('Credit Card', TransactionType.income)]),
      isNull,
    );
    expect(
      cardBillCategoryIn([
        mk('My credit card stuff', TransactionType.expense),
      ])!.name,
      'My credit card stuff',
    );
  });

  testWidgets('starts from the full amount due and pays it', (tester) async {
    final h = await _harness();
    bool? result;
    await _open(tester, h, onResult: (r) => result = r);

    expect(find.text('Outstanding'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('settle-amount')))
          .controller!
          .text,
      '1000',
    );

    await tester.tap(find.byKey(const Key('settle-save')));
    await tester.pumpAndSettle();

    expect(result, isTrue);
    final paid = h.ledger.getAll().firstWhere((t) => t.settlesCardId != null);
    expect(paid.amount, 1000);
    expect(paid.categoryName, kCardBillCategoryName);
    expect(paid.paymentMethod, 'Bank Transfer');
  });

  testWidgets('Half and Full chips set the amount', (tester) async {
    final h = await _harness(charged: 1001);
    await _open(tester, h);
    await tester.tap(find.textContaining('Half'));
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('settle-amount')))
          .controller!
          .text,
      '500.50',
    );
    await tester.tap(find.textContaining('Full'));
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('settle-amount')))
          .controller!
          .text,
      '1001',
    );
  });

  testWidgets('a tiny balance has no Half chip', (tester) async {
    final h = await _harness(charged: 1);
    await _open(tester, h);
    expect(find.textContaining('Half'), findsNothing);
  });

  testWidgets('rejects a missing or silly amount, then clears on typing', (
    tester,
  ) async {
    final h = await _harness();
    await _open(tester, h);
    await tester.enterText(find.byKey(const Key('settle-amount')), '');
    await tester.tap(find.byKey(const Key('settle-save')));
    await tester.pump();
    expect(find.text('Enter an amount above zero.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('settle-amount')), '5');
    await tester.pump();
    expect(find.text('Enter an amount above zero.'), findsNothing);
  });

  testWidgets('pays from a chosen account with its payment method', (
    tester,
  ) async {
    final h = await _harness();
    await _open(tester, h);
    await tester.tap(find.byKey(const Key('settle-from')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('GPay').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settle-save')));
    await tester.pumpAndSettle();
    final paid = h.ledger.getAll().firstWhere((t) => t.settlesCardId != null);
    expect(paid.paymentMethod, 'UPI');
    expect(paid.accountName, 'GPay');
  });

  testWidgets('paying from cash, wallet and bank use their methods', (
    tester,
  ) async {
    for (final (kind, method) in [
      ('cash', 'Cash'),
      ('wallet', 'Wallet'),
      ('bank', 'Bank Transfer'),
    ]) {
      final h = await AppHarness.create(
        ledger: [
          cardTxFixture(_card, id: 'c1', amount: 100, date: DateTime.now()),
        ],
        prefs: {'last_account_id': 'acc'},
      );
      await seed(h, cardsPath, {_card.id: _card.toMap()});
      await h.addDoc(FirestorePaths.accounts(testUid), 'acc', {
        'name': 'Acc',
        'kind': kind,
        'openingBalance': 0.0,
        'createdAt': DateTime(2026, 1, 1),
      });
      await _open(tester, h);
      await tester.tap(find.byKey(const Key('settle-save')));
      await tester.pumpAndSettle();
      final paid = h.ledger.getAll().firstWhere((t) => t.settlesCardId != null);
      expect(paid.paymentMethod, method, reason: kind);
    }
  });

  testWidgets('the date can be changed', (tester) async {
    final h = await _harness();
    await _open(tester, h);
    await tester.ensureVisible(find.text('Paid on'));
    await tester.tap(find.text('Paid on'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1').first);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Paid on'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Settle card bill'), findsOneWidget);
  });

  testWidgets('reuses the user\'s own card-bill category', (tester) async {
    final h = await _harness(
      categories: [categoryFixture(id: 'mine', name: 'Credit Card Payments')],
    );
    await _open(tester, h);
    await tester.tap(find.byKey(const Key('settle-save')));
    await tester.pumpAndSettle();
    final paid = h.ledger.getAll().firstWhere((t) => t.settlesCardId != null);
    expect(paid.categoryId, 'mine');
  });

  testWidgets('says so when the bill category cannot be created', (
    tester,
  ) async {
    final h = await _harness();
    await _open(
      tester,
      h,
      extra: [categoryRepositoryProvider.overrideWithValue(_NoCategories(h))],
    );
    await tester.tap(find.byKey(const Key('settle-save')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining("Couldn't set up the bill category"),
      findsOneWidget,
    );
  });

  testWidgets('a full free plan sends the user to the upgrade sheet', (
    tester,
  ) async {
    final h = await _harness();
    bool? result = true;
    await _open(
      tester,
      h,
      onResult: (r) => result = r,
      extra: [entryLimitCheckerProvider.overrideWith((ref) => _Blocked(ref))],
    );
    await tester.tap(find.byKey(const Key('settle-save')));
    await tester.pumpAndSettle();
    expect(result, isFalse);
    expect(find.textContaining('free entries'), findsWidgets);
  });

  testWidgets('a failed save shows the reason and stays open', (tester) async {
    final h = await _harness();
    await _open(
      tester,
      h,
      extra: [
        offlineTransactionRepositoryProvider.overrideWithValue(
          _FailingRepo(h.repo),
        ),
      ],
    );
    await tester.tap(find.byKey(const Key('settle-save')));
    await tester.pumpAndSettle();
    expect(find.text('Disk is full.'), findsOneWidget);
  });

  testWidgets('with nothing outstanding or a credit it says so', (
    tester,
  ) async {
    final h = await _harness(charged: 0);
    await _open(tester, h);
    expect(find.text('Nothing outstanding'), findsOneWidget);

    final h2 = await AppHarness.create(
      ledger: [
        txFixture(
          id: 'pay',
          amount: 50,
          date: DateTime.now(),
        ).copyWith(settlesCardId: _card.id, settlesCardName: _card.displayName),
      ],
    );
    await seed(h2, cardsPath, {_card.id: _card.toMap()});
    await tester.pumpWidget(const SizedBox());
    await _open(tester, h2);
    expect(find.text('Credit on the card'), findsOneWidget);
  });
}

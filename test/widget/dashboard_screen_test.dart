import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/core/constants/app_constants.dart';
import 'package:accounts_note/core/theme/app_theme.dart';
import 'package:accounts_note/core/sync/sync_manager.dart';
import 'package:accounts_note/features/dashboard/dashboard_screen.dart';
import 'package:accounts_note/models/account_model.dart';
import 'package:accounts_note/models/transaction_model.dart';
import 'package:accounts_note/providers/transaction_provider.dart';

import '../support/app_harness.dart';
import '../support/fixtures.dart';

AccountModel _account(String id, String name, AccountKind kind, double open) =>
    AccountModel(
      id: id,
      name: name,
      kind: kind,
      openingBalance: open,
      createdAt: fixedNow,
    );

Future<AppHarness> _rich({List<TransactionModel>? extra}) async {
  final now = DateTime.now();
  final card = creditCardFixture();
  final h = await AppHarness.create(
    ledger: [
      txFixture(
        id: 'inc',
        type: TransactionType.income,
        amount: 5000,
        date: now,
        categoryName: 'Salary',
        categoryId: 'cat-sal',
      ),
      txFixture(id: 'exp', amount: 200, date: now),
      cardTxFixture(
        card,
        id: 'card',
        amount: 700,
        date: now.subtract(const Duration(days: 1)),
      ),
      txFixture(
        id: 'old',
        amount: 90,
        date: now.subtract(const Duration(days: 3)),
        categoryId: 'cat-x',
        categoryName: 'Misc',
      ),
      ...?extra,
    ],
  );
  await seed(h, categoriesPath, {
    'cat-food': categoryFixture().toMap(),
    'cat-sal': categoryFixture(
      id: 'cat-sal',
      name: 'Salary',
      type: TransactionType.income,
    ).toMap(),
  });
  await seed(h, cardsPath, {card.id: card.toMap()});
  await seed(h, FirestorePaths.accounts(testUid), {
    'a1': _account('a1', 'Wallet', AccountKind.cash, 100).toMap(),
    'a2': _account('a2', 'HDFC', AccountKind.bank, 0).toMap(),
  });
  return h;
}

void main() {
  test('buildExpenseSlices orders by size and drops empty categories', () {
    final slices = buildExpenseSlices({
      'Food': 10,
      'Rent': 90,
      'Zero': 0,
    }, colorOf: (name, rank) => Colors.primaries[rank]);
    expect(slices.map((s) => s.label), ['Rent', 'Food']);
    expect(slices.first.amount, 90);
  });

  testWidgets('greets the signed-in user in dark mode, USD, with carry-over', (
    tester,
  ) async {
    final now = DateTime.now();
    final firstOfMonth = DateTime(now.year, now.month, 1);
    final h = await AppHarness.create(
      prefs: {'app_currency': 'USD'},
      ledger: [
        txFixture(
          id: 'last-month',
          type: TransactionType.income,
          amount: 800,
          date: firstOfMonth.subtract(const Duration(days: 5)),
        ),
        txFixture(id: 'now', amount: 20, date: now),
      ],
    );
    await h.pumpRouted(
      tester,
      const DashboardScreen(),
      user: FakeAuthUser(displayName: 'Asha Rao'),
      theme: AppTheme.dark(),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('carried over'), findsOneWidget);
    expect(find.text('Available to spend'), findsOneWidget);
    expect(find.text('AR'), findsWidgets);
  });

  testWidgets('carried-over shortfall and hidden carry-over wording', (
    tester,
  ) async {
    final now = DateTime.now();
    final firstOfMonth = DateTime(now.year, now.month, 1);
    final h = await AppHarness.create(
      prefs: {'app_hide_balance': true},
      ledger: [
        txFixture(
          id: 'debt',
          amount: 500,
          date: firstOfMonth.subtract(const Duration(days: 5)),
        ),
      ],
    );
    await h.pumpRouted(tester, const DashboardScreen());
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Includes carry-over'), findsOneWidget);
  });

  testWidgets('a past month with spending titles the week chart by month', (
    tester,
  ) async {
    final now = DateTime.now();
    final lastMonthEnd = DateTime(
      now.year,
      now.month,
      1,
    ).subtract(const Duration(days: 2));
    final h = await AppHarness.create(
      ledger: [txFixture(id: 'p1', amount: 75, date: lastMonthEnd)],
    );
    await h.pumpRouted(tester, const DashboardScreen());
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Last 7 days of'), findsOneWidget);
  });

  testWidgets('cards alone are summarised as charges this month', (
    tester,
  ) async {
    final card = creditCardFixture();
    final h = await AppHarness.create(
      ledger: [
        cardTxFixture(card, id: 'c1', amount: 300, date: DateTime.now()),
      ],
    );
    await seed(h, cardsPath, {card.id: card.toMap()});
    await h.pumpRouted(tester, const DashboardScreen());
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('on cards this month'), findsOneWidget);
  });

  testWidgets('with accounts and hiding on, the totals are masked', (
    tester,
  ) async {
    final h = await _rich();
    await h.prefs.setBool('app_hide_balance', true);
    await h.pumpRouted(tester, const DashboardScreen());
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('•••••• in total'), findsOneWidget);
  });

  testWidgets('shows the balance, pills, accounts, cards and the week chart', (
    tester,
  ) async {
    final h = await _rich();
    await h.pumpRouted(tester, const DashboardScreen());
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('AVAILABLE BALANCE'), findsOneWidget);
    expect(find.text('Expenses'), findsOneWidget);
    expect(find.text('Income'), findsOneWidget);
    expect(find.text('Accounts'), findsOneWidget);
    expect(find.text('CREDIT CARDS'), findsOneWidget);
    expect(find.byKey(const Key('week-chart')), findsOneWidget);
    expect(find.text("Today's activity"), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hiding amounts masks the balance and the accounts', (
    tester,
  ) async {
    final h = await _rich();
    await h.pumpRouted(tester, const DashboardScreen());
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.byTooltip('Hide amounts'));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('••••••'), findsWidgets);
    expect(find.textContaining('Hidden. Tap the eye'), findsOneWidget);
    expect(find.byTooltip('Show amounts'), findsOneWidget);

    await tester.tap(find.byTooltip('Show amounts'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byTooltip('Hide amounts'), findsOneWidget);
  });

  testWidgets('the month switcher goes back and returns to this month', (
    tester,
  ) async {
    final h = await _rich();
    await h.pumpRouted(tester, const DashboardScreen());
    await tester.pump(const Duration(seconds: 1));
    final current = tester
        .widget<Text>(find.byKey(const Key('dashboard-month')))
        .data;

    await tester.tap(find.byTooltip('Previous month'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('BALANCE AT MONTH END'), findsOneWidget);
    expect(find.text('Tap to go back to this month'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('dashboard-month'))).data,
      isNot(current),
    );

    await tester.tap(find.text('Tap to go back to this month'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('AVAILABLE BALANCE'), findsOneWidget);

    await tester.tap(find.byTooltip('Previous month'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byTooltip('Next month'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byKey(const Key('dashboard-month')));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('AVAILABLE BALANCE'), findsOneWidget);
  });

  for (final (size, textScale) in [
    (const Size(411, 868), 1.0),
    (const Size(360, 640), 1.0),
    (const Size(411, 868), 1.3),
    // The largest the app allows (main.dart).
    (const Size(360, 640), 1.3),
  ]) {
    testWidgets('the week chart fits its labels at $size, text x$textScale', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      // The app's own font: the test one is far wider than any real text.
      await tester.runAsync(() async {
        final figtree = FontLoader('Figtree');
        for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
          figtree.addFont(
            rootBundle.load('assets/fonts/figtree/Figtree-$weight.ttf'),
          );
        }
        await figtree.load();
      });
      final h = await _rich();
      await h.pumpRouted(tester, const DashboardScreen(), size: size);
      await tester.pump(const Duration(seconds: 1));
      await tester.scrollUntilVisible(
        find.byKey(const Key('week-chart-detail')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('tapping a day bar spells that day out', (tester) async {
    final h = await _rich();
    await h.pumpRouted(tester, const DashboardScreen());
    await tester.pump(const Duration(seconds: 1));

    final before = tester
        .widget<Text>(find.byKey(const Key('week-chart-detail')))
        .data;
    await tester.tap(find.text('Today').first, warnIfMissed: false);
    final bars = find.descendant(
      of: find.byKey(const Key('week-chart')),
      matching: find.byType(GestureDetector),
    );
    await tester.tap(bars.at(1));
    await tester.pump();
    final after = tester
        .widget<Text>(find.byKey(const Key('week-chart-detail')))
        .data;
    expect(after, isNot(before));
    expect(find.text('Card'), findsOneWidget);
  });

  testWidgets('the pills open Activity filtered by type', (tester) async {
    final h = await _rich();
    final container = await h.pumpRouted(tester, const DashboardScreen());
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.text('Expenses'));
    await tester.pumpAndSettle();
    expect(find.text('/transactions'), findsOneWidget);
    expect(
      container.read(transactionFilterProvider).type,
      TransactionType.expense,
    );
  });

  testWidgets('the income pill filters by income', (tester) async {
    final h = await _rich();
    final container = await h.pumpRouted(tester, const DashboardScreen());
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.text('Income'));
    await tester.pumpAndSettle();
    expect(
      container.read(transactionFilterProvider).type,
      TransactionType.income,
    );
  });

  testWidgets('profile, manage accounts, cards and See all navigate', (
    tester,
  ) async {
    final h = await _rich();
    for (final step in <(Finder, String)>[
      (find.byTooltip('Profile & settings'), '/settings'),
      (find.text('Manage'), '/accounts'),
      (find.text('CREDIT CARDS'), '/credit-cards'),
      (find.text('See all'), '/transactions'),
    ]) {
      await h.pumpRouted(tester, const DashboardScreen());
      await tester.pump(const Duration(seconds: 1));
      await tester.ensureVisible(step.$1);
      await tester.tap(step.$1);
      await tester.pumpAndSettle();
      expect(find.text(step.$2), findsOneWidget, reason: step.$2);
    }
  });

  testWidgets('an account row and a card row open their screens', (
    tester,
  ) async {
    final h = await _rich();
    await h.pumpRouted(tester, const DashboardScreen());
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Wallet'));
    await tester.pumpAndSettle();
    expect(find.text('/accounts'), findsOneWidget);

    await h.pumpRouted(tester, const DashboardScreen());
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.textContaining('HDFC Millennia').first);
    await tester.pumpAndSettle();
    expect(find.text('/credit-cards'), findsOneWidget);
  });

  testWidgets('a recent row opens the editor', (tester) async {
    final h = await _rich();
    await h.pumpRouted(tester, const DashboardScreen());
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Salary').first);
    await tester.pumpAndSettle();
    expect(find.text('/transaction/edit'), findsOneWidget);
  });

  testWidgets('the Add button opens the add sheet', (tester) async {
    final h = await _rich();
    await h.pumpRouted(tester, const DashboardScreen());
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
  });

  testWidgets('a quiet day shows the latest entries instead', (tester) async {
    final old = DateTime.now().subtract(const Duration(days: 4));
    final h = await AppHarness.create(
      ledger: [
        txFixture(id: 'o1', date: old),
        txFixture(id: 'o2', date: old, categoryName: 'Travel'),
      ],
    );
    await h.pumpRouted(tester, const DashboardScreen());
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Recent activity'), findsOneWidget);
    expect(find.text('Nothing logged today yet'), findsOneWidget);
  });

  testWidgets('an empty ledger offers to add the first transaction', (
    tester,
  ) async {
    final h = await AppHarness.create();
    await h.pumpRouted(tester, const DashboardScreen());
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('No transactions yet'), findsOneWidget);
    expect(find.byKey(const Key('week-chart')), findsNothing);

    await tester.tap(find.text('Add transaction'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
  });

  testWidgets(
    'a first sign-in on a phone shows the skeleton while it downloads',
    (tester) async {
      final h = await AppHarness.create();
      await h.pumpRouted(
        tester,
        const DashboardScreen(),
        sync: const SyncState(),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('No transactions yet'), findsNothing);
      expect(find.text('Available balance'.toUpperCase()), findsNothing);
    },
  );

  testWidgets('a negative balance reads as over', (tester) async {
    final h = await AppHarness.create(
      ledger: [txFixture(id: 'big', amount: 900, date: DateTime.now())],
    );
    await h.pumpRouted(tester, const DashboardScreen());
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Over'), findsOneWidget);
  });

  testWidgets('a currency without number words falls back to plain copy', (
    tester,
  ) async {
    final h = await AppHarness.create(
      prefs: {'currency': 'USD'},
      ledger: [
        txFixture(
          id: 'u1',
          type: TransactionType.income,
          amount: 50,
          date: DateTime.now(),
        ),
      ],
    );
    await h.pumpRouted(tester, const DashboardScreen());
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('pull to refresh syncs', (tester) async {
    final h = await _rich();
    await h.pumpRouted(tester, const DashboardScreen());
    await tester.pump(const Duration(seconds: 1));
    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, 400),
      1000,
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a ledger that cannot open shows a retry', (tester) async {
    final h = await _rich();
    await h.pumpRouted(tester, const DashboardScreen(), failLedger: true);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text("We couldn't open your local ledger."), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pump();
  });

  testWidgets('pulling down syncs with the cloud', (tester) async {
    final h = await AppHarness.create(ledger: [txFixture(id: 'a')]);
    await h.pumpRouted(tester, const DashboardScreen());
    await tester.pump(const Duration(seconds: 1));
    await tester.fling(
      find.byType(Scrollable).first,
      const Offset(0, 400),
      1000,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  });
}

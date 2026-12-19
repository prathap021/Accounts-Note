import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/core/constants/app_constants.dart';
import 'package:accounts_note/data/repositories/transaction_repository.dart';
import 'package:accounts_note/features/transactions/transactions_screen.dart';
import 'package:accounts_note/models/transaction_model.dart';
import 'package:accounts_note/providers/transaction_provider.dart';

import '../support/app_harness.dart';
import '../support/fixtures.dart';

Future<AppHarness> _ledger({List<TransactionModel>? more}) async {
  final now = DateTime.now();
  final card = creditCardFixture();
  final h = await AppHarness.create(
    ledger: [
      txFixture(
        id: 'inc',
        type: TransactionType.income,
        amount: 5000,
        date: now,
        categoryId: 'cat-sal',
        categoryName: 'Salary',
        note: 'Pay',
      ),
      txFixture(id: 'exp', amount: 200, date: now, note: 'Lunch'),
      cardTxFixture(
        card,
        id: 'card',
        amount: 700,
        date: now.subtract(const Duration(days: 1)),
      ),
      txFixture(
        id: 'older',
        amount: 90,
        date:
            DateTime(
              now.year,
              1,
              2,
            ).isBefore(now.subtract(const Duration(days: 3)))
            ? DateTime(now.year, 1, 2)
            : now.subtract(const Duration(days: 4)),
        note: 'Misc',
      ),
      txFixture(
        id: 'prev-year',
        amount: 15,
        date: DateTime(now.year - 1, 6, 5),
        note: 'Ancient',
      ),
      ...?more,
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
  return h;
}

Future<ProviderContainer> _open(WidgetTester tester, AppHarness h) async {
  final c = await h.pumpRouted(tester, const TransactionsScreen());
  c.listen(allTransactionsStreamProvider, (_, _) {});
  await tester.pump(const Duration(seconds: 1));
  return c;
}

Future<void> _openFilters(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.tune_rounded));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('groups the ledger by day with day totals', (tester) async {
    final h = await _ledger();
    await _open(tester, h);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.text('Lunch'), findsOneWidget);
    expect(find.textContaining(RegExp(r'Jun 5, \d{4}')), findsOneWidget);
  });

  testWidgets('tapping an entry opens the editor; swiping right edits', (
    tester,
  ) async {
    final h = await _ledger();
    await _open(tester, h);
    await tester.tap(find.text('Lunch'));
    await tester.pumpAndSettle();
    expect(find.text('/transaction/edit'), findsOneWidget);
  });

  testWidgets('swipe right opens the editor too', (tester) async {
    final h = await _ledger();
    await _open(tester, h);
    await tester.drag(find.text('Lunch'), const Offset(500, 0));
    await tester.pumpAndSettle();
    expect(find.text('/transaction/edit'), findsOneWidget);
  });

  testWidgets('swipe left deletes after confirming, with undo', (tester) async {
    final h = await _ledger();
    await _open(tester, h);
    await tester.drag(find.text('Lunch'), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.text('Delete this transaction?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Lunch'), findsNothing);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('an empty ledger invites the first entry', (tester) async {
    final h = await AppHarness.create();
    await _open(tester, h);
    expect(find.text('Nothing logged yet'), findsOneWidget);
    await tester.tap(find.text('Add transaction'));
    await tester.pumpAndSettle();
  });

  testWidgets('the Add button opens the add sheet', (tester) async {
    final h = await _ledger();
    await _open(tester, h);
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
  });

  testWidgets('search narrows the list, shows a chip, and clears', (
    tester,
  ) async {
    final h = await _ledger();
    await _open(tester, h);
    await tester.enterText(find.byType(TextField), 'lunch');
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Pay'), findsNothing);
    expect(find.text('"lunch"'), findsOneWidget);
    expect(find.text('Clear all'), findsOneWidget);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Pay'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'lunch');
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byIcon(Icons.close_rounded).first);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Pay'), findsOneWidget);
  });

  testWidgets('a search with no hits offers to clear the filters', (
    tester,
  ) async {
    final h = await _ledger();
    await _open(tester, h);
    await tester.enterText(find.byType(TextField), 'zzzzz');
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('No matches'), findsOneWidget);
    await tester.tap(find.text('Clear filters'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('No matches'), findsNothing);
  });

  testWidgets('the filter sheet applies type and category, chips remove them', (
    tester,
  ) async {
    final h = await _ledger();
    final c = await _open(tester, h);
    await _openFilters(tester);
    expect(find.text('Tap any filter to see its total here.'), findsOneWidget);
    await tester.tap(find.text('Expense').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Food'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(c.read(transactionFilterProvider).type, TransactionType.expense);
    expect(find.text('Pay'), findsNothing);
    // Removing the type chip also drops the category.
    await tester.tap(find.byIcon(Icons.close_rounded).first);
    await tester.pumpAndSettle();
    expect(c.read(transactionFilterProvider).type, isNull);
    expect(c.read(transactionFilterProvider).categoryId, isNull);
  });

  testWidgets('income filter, then category chip removal', (tester) async {
    final h = await _ledger();
    final c = await _open(tester, h);
    await _openFilters(tester);
    await tester.tap(find.text('Income').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Salary'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'All').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Salary'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(find.text('Salary'), findsWidgets);
    // Remove only the category chip (the second chip).
    await tester.tap(find.byIcon(Icons.close_rounded).at(1));
    await tester.pumpAndSettle();
    expect(c.read(transactionFilterProvider).categoryId, isNull);
    expect(c.read(transactionFilterProvider).type, TransactionType.income);
  });

  testWidgets('credit-card filters: any card, one card, back to any', (
    tester,
  ) async {
    final h = await _ledger();
    final c = await _open(tester, h);
    await _openFilters(tester);
    await tester.tap(find.text('All cards'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(find.text('All credit cards'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close_rounded).first);
    await tester.pumpAndSettle();
    expect(c.read(transactionFilterProvider).paymentMethod, isNull);

    await _openFilters(tester);
    final card = creditCardFixture();
    await tester.tap(find.widgetWithText(ChoiceChip, card.displayName));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Any'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, card.displayName));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(c.read(transactionFilterProvider).creditCardId, card.id);
    expect(find.text(card.displayName), findsWidgets);
    await tester.tap(find.byIcon(Icons.close_rounded).first);
    await tester.pumpAndSettle();
    expect(c.read(transactionFilterProvider).creditCardId, isNull);
  });

  testWidgets('a date range shows as a chip and can be cleared', (
    tester,
  ) async {
    final h = await _ledger();
    final c = await _open(tester, h);
    final now = DateTime.now();
    c
        .read(transactionFilterProvider.notifier)
        .update(
          TransactionFilter(
            startDate: DateTime(now.year - 2),
            endDate: now.add(const Duration(days: 1)),
          ),
        );
    await tester.pump(const Duration(seconds: 1));
    expect(find.byIcon(Icons.date_range_rounded), findsOneWidget);
    await _openFilters(tester);
    expect(find.byTooltip('Clear date range'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear date range'));
    await tester.pumpAndSettle();
    expect(find.text('Any date'), findsOneWidget);
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(c.read(transactionFilterProvider).isEmpty, isTrue);
  });

  testWidgets('picking a date range in the sheet applies it', (tester) async {
    final h = await _ledger();
    final c = await _open(tester, h);
    await _openFilters(tester);
    await tester.tap(find.text('Any date'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('10').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('12').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(c.read(transactionFilterProvider).startDate, isNotNull);
    expect(c.read(transactionFilterProvider).endDate!.hour, 23);
  });

  testWidgets('a filter with no matches says so in the sheet', (tester) async {
    final h = await _ledger();
    await _open(tester, h);
    await _openFilters(tester);
    await tester.tap(find.text('Income').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('All cards'));
    await tester.pumpAndSettle();
    expect(find.text('No transactions match this selection.'), findsOneWidget);
  });

  testWidgets('without a card the sheet offers to add one', (tester) async {
    final h = await AppHarness.create(ledger: [txFixture()]);
    await _open(tester, h);
    await _openFilters(tester);
    await tester.tap(find.text('Add a credit card'));
    await tester.pumpAndSettle();
    expect(find.text('/credit-cards'), findsOneWidget);
  });

  testWidgets('a long ledger loads in pages and ends with a count', (
    tester,
  ) async {
    final now = DateTime.now();
    final many = [
      for (var i = 0; i < 130; i++)
        txFixture(
          id: 'm$i',
          amount: 1.0 + i,
          date: now.subtract(Duration(days: 10 + i)),
          note: 'n$i',
        ),
    ];
    final h = await AppHarness.create(ledger: many);
    await _open(tester, h);
    expect(find.byKey(const Key('activity-loading-more')), findsNothing);
    for (var i = 0; i < 12; i++) {
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -3000));
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.byKey(const Key('activity-end')), findsOneWidget);
    expect(find.text('All 130 entries shown'), findsOneWidget);
  });

  testWidgets('a ledger that cannot open shows a retry', (tester) async {
    final h = await _ledger();
    await h.pumpRouted(
      tester,
      const TransactionsScreen(),
      extra: [
        transactionsStreamProvider.overrideWith(
          (ref) => Stream<List<TransactionModel>>.error('x'),
        ),
      ],
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text("We couldn't load your transactions."), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pump();
  });

  testWidgets('shows the skeleton while the first sync is pending', (
    tester,
  ) async {
    final h = await AppHarness.create();
    await h.pumpRouted(tester, const TransactionsScreen());
    expect(find.byType(CustomScrollView), findsOneWidget);
  });
}

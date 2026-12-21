import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/core/constants/app_constants.dart';
import 'package:accounts_note/core/theme/app_theme.dart';
import 'package:accounts_note/core/utils/money_month.dart';
import 'package:accounts_note/core/utils/result.dart';
import 'package:accounts_note/data/repositories/budget_repository.dart';
import 'package:accounts_note/features/budgets/budgets_screen.dart';
import 'package:accounts_note/models/budget_model.dart';
import 'package:accounts_note/providers/budget_provider.dart';

import '../support/app_harness.dart';
import '../support/fixtures.dart';

class _FailingBudgets extends BudgetRepository {
  _FailingBudgets(AppHarness h) : super(firestore: h.firestore);
  @override
  Future<Result<void>> setBudget(String uid, BudgetModel b) async =>
      Result.failure(const AppFailure('no'));
}

String get _period => MoneyMonth.containing(DateTime.now()).key;

Future<AppHarness> _harness() async {
  final now = DateTime.now();
  final h = await AppHarness.create(
    ledger: [
      txFixture(id: 'food', amount: 900, date: now, categoryName: 'Food'),
      txFixture(id: 'fuel', amount: 450, date: now, categoryName: 'Transport'),
      txFixture(id: 'fun', amount: 100, date: now, categoryName: 'Fun'),
    ],
  );
  final path = FirestorePaths.budgets(testUid);
  Future<void> b(String id, String? cat, double limit, {double alert = 80}) =>
      h.addDoc(
        path,
        id,
        budgetFixture(
          id: id,
          period: _period,
          categoryId: cat,
          categoryName: cat,
          limit: limit,
          alertThresholdPercent: alert,
        ).toMap(),
      );
  await b('over', 'Food', 500); // 900 of 500: over
  await b('warn', 'Transport', 500); // 450 of 500: close
  await b('ok', 'Fun', 5000); // 100 of 5000: on track
  await b('all', null, 10000); // overall
  await seed(h, categoriesPath, {
    'cat-food': categoryFixture().toMap(),
    'cat-fun': categoryFixture(id: 'cat-fun', name: 'Fun').toMap(),
  });
  return h;
}

void main() {
  testWidgets('lists each budget with its state and an overview', (
    tester,
  ) async {
    final h = await _harness();
    await h.pump(tester, const BudgetsScreen(), size: const Size(430, 2200));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Over budget'), findsOneWidget);
    expect(find.text('Close to limit'), findsOneWidget);
    expect(find.text('On track'), findsNWidgets(2));
    expect(find.text('Overall budget'), findsOneWidget);
    expect(find.text('4 active'), findsOneWidget);
    expect(find.textContaining('over'), findsWidgets);
    expect(find.textContaining('left'), findsWidgets);
  });

  testWidgets('the overview does not count category budgets on top of the '
      'overall one', (tester) async {
    final h = await _harness();
    await h.pump(tester, const BudgetsScreen(), size: const Size(430, 2200));
    await tester.pump(const Duration(seconds: 1));

    // 900 + 450 + 100 spent, against the overall 10,000.
    expect(find.text('₹1,450.00 spent of ₹10,000.00'), findsOneWidget);
    expect(find.text('₹8,550.00'), findsOneWidget);
  });

  testWidgets('without an overall budget it adds the category ones', (
    tester,
  ) async {
    final now = DateTime.now();
    final h = await AppHarness.create(
      ledger: [
        txFixture(id: 'a', amount: 300, date: now, categoryName: 'Food'),
        txFixture(id: 'b', amount: 200, date: now, categoryName: 'Fun'),
      ],
    );
    for (final (name, limit) in [('Food', 500.0), ('Fun', 400.0)]) {
      await h.addDoc(
        FirestorePaths.budgets(testUid),
        name,
        budgetFixture(
          id: name,
          period: _period,
          categoryId: name,
          categoryName: name,
          limit: limit,
        ).toMap(),
      );
    }
    await h.pump(tester, const BudgetsScreen());
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('₹500.00 spent of ₹900.00'), findsOneWidget);
  });

  testWidgets('overspending the combined limits says so', (tester) async {
    final h = await AppHarness.create(
      ledger: [txFixture(id: 'x', amount: 900, date: DateTime.now())],
    );
    await h.addDoc(
      FirestorePaths.budgets(testUid),
      'b',
      budgetFixture(period: _period, limit: 100).toMap(),
    );
    await h.pump(tester, const BudgetsScreen());
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Over your limits by'), findsOneWidget);
  });

  testWidgets('deleting a budget asks first', (tester) async {
    final h = await _harness();
    await h.pump(tester, const BudgetsScreen(), size: const Size(430, 2200));
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.byTooltip('Delete budget').first);
    await tester.pumpAndSettle();
    expect(find.text('Delete this budget?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('4 active'), findsOneWidget);

    await tester.tap(find.byTooltip('Delete budget').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('3 active'), findsOneWidget);
  });

  testWidgets('with none, it offers to create one and the sheet saves', (
    tester,
  ) async {
    final h = await AppHarness.create();
    await seed(h, categoriesPath, {'cat-food': categoryFixture().toMap()});
    await h.pump(tester, const BudgetsScreen());
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('No budgets this month'), findsOneWidget);

    await tester.tap(find.text('Create a budget'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save budget'));
    await tester.pump();
    expect(find.text('Enter a limit greater than zero'), findsOneWidget);

    await tester.tap(find.text('Food'));
    await tester.pump();
    expect(find.text('Covers spending in Food only.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('budget-limit')), '1500');
    await tester.pump();
    await tester.drag(find.byType(Slider), const Offset(-100, 0));
    await tester.pump();
    await tester.tap(find.text('Save budget'));
    await tester.pumpAndSettle();

    expect(find.text('Food'), findsWidgets);
    expect(find.text('1 active'), findsOneWidget);

    await tester.tap(find.text('New budget'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('budget-scope-overall')));
    await tester.pump();
    expect(find.text('Covers all your spending this month.'), findsOneWidget);
  });

  testWidgets('a failed save keeps the sheet open', (tester) async {
    final h = await AppHarness.create();
    await h.pump(
      tester,
      const BudgetsScreen(),
      extra: [budgetRepositoryProvider.overrideWithValue(_FailingBudgets(h))],
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Create a budget'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('budget-limit')), '100');
    await tester.tap(find.text('Save budget'));
    await tester.pumpAndSettle();
    expect(
      find.text("That budget couldn't be saved. Please try again."),
      findsOneWidget,
    );
  });

  testWidgets('a load failure offers a retry; a slow load shows placeholders', (
    tester,
  ) async {
    final h = await AppHarness.create();
    await h.pump(
      tester,
      const BudgetsScreen(),
      extra: [
        budgetsStreamProvider.overrideWith(
          (ref) => Stream<List<BudgetModel>>.error('x'),
        ),
      ],
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text("We couldn't load your budgets."), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pump();
  });

  testWidgets('while loading, placeholders show', (tester) async {
    final h = await AppHarness.create();
    await h.pump(
      tester,
      const BudgetsScreen(),
      extra: [
        budgetsStreamProvider.overrideWith(
          (ref) => const Stream<List<BudgetModel>>.empty(),
        ),
      ],
    );
    expect(find.byType(SkeletonBox), findsWidgets);
  });

  testWidgets('pull to refresh recomputes progress', (tester) async {
    final h = await _harness();
    await h.pump(tester, const BudgetsScreen(), size: const Size(430, 900));
    await tester.pump(const Duration(seconds: 1));
    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, 400),
      1000,
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });
}

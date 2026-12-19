import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/core/theme/app_theme.dart';
import 'package:accounts_note/features/budgets/budgets_screen.dart';
import 'package:accounts_note/providers/budget_provider.dart';
import 'package:accounts_note/providers/category_provider.dart';
import 'package:accounts_note/providers/settings_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fixtures.dart';

/// The New budget sheet: categories as tappable chips with Overall first,
/// a large limit field, and an alert card that names the amount.
void main() {
  Future<void> openSheet(WidgetTester tester) async {
    // A small phone, so an overflow would show.
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final categories = [
      for (final (i, name) in [
        'Food', 'Transport', 'Shopping', 'Bills', 'Health',
        'Entertainment', 'Education', 'Groceries',
      ].indexed)
        categoryFixture(id: 'c$i', name: name),
    ];

    await tester.pumpWidget(ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        deviceCountryProvider.overrideWithValue('IN'),
        currentPeriodProvider.overrideWithValue('2026-12'),
        budgetsStreamProvider.overrideWith((ref) => Stream.value(const [])),
        budgetProgressProvider.overrideWith((ref) async => const {}),
        allCategoriesStreamProvider
            .overrideWith((ref) => Stream.value(categories)),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const BudgetsScreen(),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New budget').first);
    await tester.pumpAndSettle();
  }

  testWidgets('Overall is chosen first; a category can be picked instead', (
    tester,
  ) async {
    await openSheet(tester);

    expect(find.text('Budget for'.toUpperCase()), findsOneWidget);
    expect(find.text('December 2026'), findsWidgets);
    expect(find.text('Covers all your spending this month.'), findsOneWidget);
    expect(find.text('Groceries'), findsOneWidget);

    await tester.tap(find.text('Transport'));
    await tester.pump();
    expect(find.text('Covers spending in Transport only.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('budget-scope-overall')));
    await tester.pump();
    expect(find.text('Covers all your spending this month.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the alert names the amount it fires at', (tester) async {
    await openSheet(tester);

    expect(find.text('When spending reaches this share'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('budget-limit')), '10000');
    await tester.pump();
    expect(find.text('When spending reaches ₹8,000.00'), findsOneWidget);
    expect(find.text('80%'), findsOneWidget);
  });

  testWidgets('saving with no limit says what is missing', (tester) async {
    await openSheet(tester);

    await tester.ensureVisible(find.text('Save budget'));
    await tester.tap(find.text('Save budget'));
    await tester.pump();
    expect(find.text('Enter a limit greater than zero'), findsOneWidget);
  });
}

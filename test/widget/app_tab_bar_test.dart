import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/widgets/app_tab_bar.dart';

/// The Telegram-style bottom bar: every tab can be reached, the current one
/// is announced as selected, and the selection pill follows the current tab.
void main() {
  const tabs = [
    AppTab(icon: Icons.home_outlined, selectedIcon: Icons.home, label: 'Home'),
    AppTab(
      icon: Icons.receipt_long_outlined,
      selectedIcon: Icons.receipt_long,
      label: 'Activity',
    ),
    AppTab(
      icon: Icons.pie_chart_outline,
      selectedIcon: Icons.pie_chart,
      label: 'Budgets',
    ),
    AppTab(
      icon: Icons.insights_outlined,
      selectedIcon: Icons.insights,
      label: 'Reports',
    ),
  ];

  Widget bar(int selected, ValueChanged<int> onSelected,
          {bool disableAnimations = false}) =>
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(400, 800),
            disableAnimations: disableAnimations,
          ),
          child: Scaffold(
            bottomNavigationBar: Padding(
              padding: const EdgeInsets.all(16),
              child: AppTabBar(
                tabs: tabs,
                selectedIndex: selected,
                onSelected: onSelected,
              ),
            ),
          ),
        ),
      );

  /// The selection pill: the one positioned child of the bar's stack.
  Rect pillRect(WidgetTester tester) => tester.getRect(find.descendant(
        of: find.byType(AnimatedPositioned),
        matching: find.byType(DecoratedBox),
      ));

  testWidgets('tapping a tab reports its index', (tester) async {
    final taps = <int>[];
    await tester.pumpWidget(bar(0, taps.add));

    await tester.tap(find.text('Budgets'));
    await tester.tap(find.byIcon(Icons.insights_outlined));
    await tester.pumpAndSettle();

    expect(taps, [2, 3]);
  });

  testWidgets('the current tab shows its filled icon and is announced as '
      'selected', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(bar(1, (_) {}));

    expect(find.byIcon(Icons.receipt_long), findsOneWidget);
    expect(find.byIcon(Icons.home_outlined), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Activity')),
      matchesSemantics(
        label: 'Activity',
        isButton: true,
        isSelected: true,
        hasSelectedState: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Home')),
      matchesSemantics(
        label: 'Home',
        isButton: true,
        hasSelectedState: true,
        hasTapAction: true,
      ),
    );
    semantics.dispose();
  });

  testWidgets('the pill slides under the newly selected tab', (tester) async {
    await tester.pumpWidget(bar(0, (_) {}));
    final home = tester.getRect(find.text('Home'));
    expect(pillRect(tester).contains(home.center), isTrue);

    await tester.pumpWidget(bar(3, (_) {}));
    await tester.pump(const Duration(milliseconds: 100));
    final midway = pillRect(tester);
    await tester.pumpAndSettle();
    final reports = tester.getRect(find.text('Reports'));

    expect(midway.contains(reports.center), isFalse,
        reason: 'the pill moves over time rather than jumping');
    expect(pillRect(tester).contains(reports.center), isTrue);
    expect(find.byIcon(Icons.insights), findsOneWidget);
  });

  testWidgets('with animations turned off, the pill moves at once',
      (tester) async {
    await tester.pumpWidget(bar(0, (_) {}, disableAnimations: true));
    await tester.pumpWidget(bar(2, (_) {}, disableAnimations: true));
    await tester.pump();

    final budgets = tester.getRect(find.text('Budgets'));
    expect(pillRect(tester).contains(budgets.center), isTrue);
  });
}

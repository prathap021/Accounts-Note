import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/core/constants/app_constants.dart';
import 'package:accounts_note/models/subscription_plan.dart';
import 'package:accounts_note/providers/subscription_provider.dart';
import 'package:accounts_note/widgets/add_transaction_sheet.dart';

import '../support/app_harness.dart';

class _Checker implements EntryLimitChecker {
  _Checker(this.result);
  final EntryLimitReached? result;
  @override
  Future<EntryLimitReached?> check(TransactionType type) async => result;
}

void main() {
  Future<void> open(WidgetTester tester, EntryLimitReached? blocked) async {
    final h = await AppHarness.create();
    await h.pumpRouted(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showAddTransactionSheet(context),
            child: const Text('add'),
          ),
        ),
      ),
      extra: [entryLimitCheckerProvider.overrideWithValue(_Checker(blocked))],
    );
    await tester.tap(find.text('add'));
    await tester.pumpAndSettle();
  }

  testWidgets('Income opens the form when the allowance is left', (
    tester,
  ) async {
    await open(tester, null);
    await tester.tap(find.text('Income'));
    await tester.pumpAndSettle();
    expect(find.text('/transaction/add'), findsOneWidget);
  });

  testWidgets('Expense opens the form when the allowance is left', (
    tester,
  ) async {
    await open(tester, null);
    await tester.tap(find.text('Expense'));
    await tester.pumpAndSettle();
    expect(find.text('/transaction/add'), findsOneWidget);
  });

  testWidgets('a used-up allowance shows the limit sheet instead', (
    tester,
  ) async {
    await open(
      tester,
      EntryLimitReached(
        type: TransactionType.expense,
        plan: SubscriptionPlan.free,
        limit: 30,
      ),
    );
    await tester.tap(find.text('Expense'));
    await tester.pumpAndSettle();
    expect(find.text('Free entries used up'), findsOneWidget);
    expect(find.text('/transaction/add'), findsNothing);
  });
}

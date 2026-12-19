import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/providers/transaction_provider.dart';
import 'package:accounts_note/widgets/undo_delete.dart';

import '../support/fixtures.dart';

void main() {
  testWidgets('Deleted · Undo counts down and hides itself after 5 seconds', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => showUndoDelete(
                  ScaffoldMessenger.of(context),
                  ref.read(transactionActionsProvider.notifier),
                  txFixture(categoryName: 'Food'),
                ),
                child: const Text('delete'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('delete'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300)); // slides in

    expect(find.text('Deleted Food entry'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
    expect(find.byKey(const Key('undo-countdown')), findsOneWidget);
    expect(find.text('5'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    expect(find.text('3'), findsOneWidget, reason: 'the seconds count down');

    // Past the 5 seconds, plus the slide out.
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Deleted Food entry'), findsNothing);
    expect(find.text('Undo'), findsNothing);
  });
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/core/constants/app_constants.dart';
import 'package:accounts_note/features/reports/reports_screen.dart';
import 'package:accounts_note/models/transaction_model.dart';
import 'package:accounts_note/providers/transaction_provider.dart';

import '../support/app_harness.dart';
import '../support/fixtures.dart';

Future<AppHarness> _ledger({bool empty = false}) async {
  final now = DateTime.now();
  final h = await AppHarness.create(
    ledger: empty
        ? const []
        : [
            txFixture(
              id: 'pay',
              type: TransactionType.income,
              amount: 5000,
              date: now,
              categoryId: 'cat-sal',
              categoryName: 'Salary',
            ),
            txFixture(id: 'food', amount: 300, date: now),
            txFixture(
              id: 'rent',
              amount: 900,
              date: now,
              categoryId: 'cat-rent',
              categoryName: 'Rent',
            ),
            txFixture(
              id: 'misc',
              amount: 100,
              date: now,
              categoryId: 'cat-x',
              categoryName: 'Misc',
            ),
          ],
  );
  await seed(h, categoriesPath, {
    'cat-food': categoryFixture().toMap(),
    'cat-sal': categoryFixture(
      id: 'cat-sal',
      name: 'Salary',
      type: TransactionType.income,
    ).toMap(),
    'cat-rent': categoryFixture(id: 'cat-rent', name: 'Rent').toMap(),
  });
  return h;
}

void main() {
  testWidgets('shows totals, the donut and category rows', (tester) async {
    final h = await _ledger();
    await h.pumpRouted(tester, const ReportsScreen());
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Reports'), findsOneWidget);
    expect(find.byKey(const Key('report-donut')), findsOneWidget);
    expect(find.text('Rent'), findsWidgets);
  });

  testWidgets('tapping a category lists its entries on Activity', (
    tester,
  ) async {
    final h = await _ledger();
    final c = await h.pumpRouted(tester, const ReportsScreen());
    await tester.pump(const Duration(seconds: 1));
    await tester.ensureVisible(find.text('Rent').first);
    await tester.tap(find.text('Rent').first);
    await tester.pumpAndSettle();
    expect(find.text('/transactions'), findsOneWidget);
    final f = c.read(transactionFilterProvider);
    expect(f.categoryId, 'cat-rent');
    expect(f.type, TransactionType.expense);
  });

  testWidgets('tapping a donut segment shows its share, tapping again clears', (
    tester,
  ) async {
    final h = await _ledger();
    await h.pumpRouted(tester, const ReportsScreen());
    await tester.pump(const Duration(seconds: 1));
    final donut = find.byKey(const Key('report-donut'));
    await tester.ensureVisible(donut);
    await tester.pumpAndSettle();
    final box = tester.getRect(donut);
    // The first slice starts at the top and runs clockwise: the ring's
    // top, just right of centre, is inside it.
    final spot = Offset(box.center.dx + 6, box.center.dy - 72 - 16);
    await tester.tapAt(spot);
    await tester.pumpAndSettle();
    expect(find.textContaining('%'), findsWidgets);
    await tester.tapAt(spot);
    await tester.pumpAndSettle();
    expect(find.text('Total expenses'), findsOneWidget);
  });

  testWidgets('presets switch the period; nothing yet is explained', (
    tester,
  ) async {
    final h = await _ledger(empty: true);
    await h.pumpRouted(tester, const ReportsScreen());
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Nothing to report yet'), findsOneWidget);
    await tester.tap(find.text('Year'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Week'));
    await tester.pumpAndSettle();
    expect(find.text('Nothing to report yet'), findsOneWidget);
  });

  testWidgets('exporting an empty period says there is nothing to export', (
    tester,
  ) async {
    final h = await _ledger(empty: true);
    await h.pumpRouted(tester, const ReportsScreen());
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byTooltip('Export report'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Nothing to export in this period.'), findsOneWidget);
  });

  testWidgets(
    'exporting a spreadsheet writes the file and opens the share sheet',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('report_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var shared = 0;
      messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => dir.path,
      );
      messenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        (call) async {
          shared++;
          return 'dev.fluttercommunity.plus/share/success';
        },
      );
      addTearDown(() {
        messenger.setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
        messenger.setMockMethodCallHandler(
          const MethodChannel('dev.fluttercommunity.plus/share'),
          null,
        );
      });

      final h = await _ledger();
      await h.pumpRouted(
        tester,
        const ReportsScreen(),
        size: const Size(800, 1800),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.byTooltip('Export report'));
      await tester.pumpAndSettle();
      expect(find.text('PDF document'), findsOneWidget);
      await tester.tap(find.text('Excel spreadsheet'));
      await tester.pumpAndSettle();
      for (var i = 0; i < 60 && shared == 0; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      expect(shared, 1);
    },
  );

  testWidgets('a failed export is reported', (tester) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => throw PlatformException(code: 'x'),
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        null,
      ),
    );
    final h = await _ledger();
    await h.pumpRouted(
      tester,
      const ReportsScreen(),
      size: const Size(800, 1800),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byTooltip('Export report'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('PDF document'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Could not create the'), findsOneWidget);
  });
}

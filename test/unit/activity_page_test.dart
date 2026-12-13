import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/features/transactions/transactions_screen.dart';
import 'package:accounts_note/models/transaction_model.dart';

import '../support/fixtures.dart';

/// [perDay] entries on each of [days] days, newest first, as the store
/// gives them.
List<TransactionModel> ledger({required int days, required int perDay}) => [
  for (var d = 0; d < days; d++)
    for (var i = 0; i < perDay; i++)
      txFixture(
        id: 'd$d-$i',
        date: DateTime(2026, 12, 13, 20 - i).subtract(Duration(days: d)),
      ),
];

void main() {
  group('Activity pages', () {
    test('the first page is 50 entries when a day ends there', () {
      final all = ledger(days: 20, perDay: 5);
      final page = activityPage(all, activityPageSize);
      expect(activityPageSize, 50);
      expect(page, hasLength(50));
      expect(page, all.take(50));
    });

    test('a day is never cut in half: the page runs to its end', () {
      // 7 a day: the 50th entry is the 1st of day 8, so the page takes
      // the rest of that day too.
      final all = ledger(days: 20, perDay: 7);
      final page = activityPage(all, activityPageSize);
      expect(page, hasLength(56));
      expect(page.last.id, 'd7-6');
    });

    test('the next page adds 50 more', () {
      final all = ledger(days: 40, perDay: 5);
      expect(activityPage(all, 2 * activityPageSize), hasLength(100));
    });

    test('a short ledger is shown whole', () {
      final all = ledger(days: 3, perDay: 4);
      expect(activityPage(all, activityPageSize), same(all));
      expect(activityPage(const [], activityPageSize), isEmpty);
    });
  });
}

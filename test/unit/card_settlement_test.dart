import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/core/constants/app_constants.dart';
import 'package:accounts_note/core/sync/sync_manager.dart';
import 'package:accounts_note/data/local/sync_status.dart';
import 'package:accounts_note/data/repositories/offline_transaction_repository.dart';
import 'package:accounts_note/data/repositories/transaction_repository.dart';
import 'package:accounts_note/features/credit_cards/card_settlement_sheet.dart';
import 'package:accounts_note/models/category_model.dart';
import 'package:accounts_note/models/transaction_model.dart';
import 'package:accounts_note/providers/credit_card_provider.dart';
import 'package:accounts_note/providers/transaction_provider.dart';

import '../support/fixtures.dart';

/// Paying a credit card's bill: the card's outstanding drops, the cash
/// balance drops (money left an account), and the purchases it pays for are
/// not counted a second time in spending views.
void main() {
  TransactionModel payment(String card, double amount, {DateTime? date}) {
    final when = date ?? DateTime(2026, 9, 25);
    return TransactionModel(
      id: 'pay-$card-$amount',
      type: TransactionType.expense,
      amount: amount,
      categoryId: 'cat-bill',
      categoryName: 'Credit card bill',
      date: when,
      paymentMethod: 'Bank Transfer',
      accountId: 'sbi',
      settlesCardId: card,
      settlesCardName: 'HDFC ••4242',
      createdAt: when,
      updatedAt: when,
    );
  }

  group('outstanding per card', () {
    test('charges, less refunds to the card, less payments', () {
      final owed = creditCardOutstandingFor([
        txFixture(id: 'shoes', amount: 1200, creditCardId: 'hdfc'),
        txFixture(id: 'fuel', amount: 800, creditCardId: 'hdfc'),
        txFixture(
          id: 'refund',
          type: TransactionType.income,
          amount: 200,
          creditCardId: 'hdfc',
        ),
        payment('hdfc', 1000),
        txFixture(id: 'other', amount: 500, creditCardId: 'axis'),
        txFixture(id: 'cash', amount: 999),
      ]);

      expect(owed['hdfc'], 800);
      expect(owed['axis'], 500);
      expect(owed.containsKey(null), isFalse);
    });

    test('paying more than was charged leaves a credit balance', () {
      final owed = creditCardOutstandingFor([
        txFixture(id: 'a', amount: 300, creditCardId: 'hdfc'),
        payment('hdfc', 500),
      ]);
      expect(owed['hdfc'], -200);
    });

    test('deleted entries do not count', () {
      final owed = creditCardOutstandingFor([
        txFixture(id: 'a', amount: 300, creditCardId: 'hdfc'),
        payment('hdfc', 300).copyWith(pendingOp: PendingOp.delete),
      ]);
      expect(owed['hdfc'], 300);
    });
  });

  group('the bill category', () {
    CategoryModel cat(String id, String name, TransactionType type) =>
        CategoryModel(
          id: id,
          name: name,
          icon: 'category',
          color: 0,
          type: type,
          createdAt: DateTime(2026),
        );

    test("uses the user's own credit card category", () {
      final found = cardBillCategoryIn([
        cat('food', 'Food', TransactionType.expense),
        cat('cc', 'Credit Card', TransactionType.expense),
      ]);
      expect(found?.id, 'cc');
    });

    test('prefers an exact "Credit card bill"', () {
      final found = cardBillCategoryIn([
        cat('cc', 'Credit Card', TransactionType.expense),
        cat('bill', 'credit card bill', TransactionType.expense),
      ]);
      expect(found?.id, 'bill');
    });

    test('ignores income categories, and finds none when there is none', () {
      expect(
        cardBillCategoryIn([
          cat('cb', 'Credit card cashback', TransactionType.income),
          cat('food', 'Food', TransactionType.expense),
        ]),
        isNull,
      );
    });
  });

  group('totals', () {
    late HiveHarness hive;
    late OfflineTransactionRepository repo;
    final start = DateTime(2026, 9, 1);
    final end = DateTime(2026, 9, 30, 23, 59, 59);

    setUp(() async {
      hive = HiveHarness();
      await hive.setUp();
      final firestore = FakeFirebaseFirestore();
      repo = OfflineTransactionRepository(
        store: hive.store,
        remote: TransactionRepository(firestore: firestore),
        syncManager: SyncManager(
          store: hive.store,
          repository: TransactionRepository(firestore: firestore),
        ),
        autoSync: false,
      );
      await hive.store.putAll([
        txFixture(id: 'salary', type: TransactionType.income, amount: 50000,
            date: DateTime(2026, 9, 1)),
        txFixture(id: 'groceries', amount: 2000, date: DateTime(2026, 9, 3)),
        txFixture(
          id: 'tv',
          amount: 30000,
          categoryName: 'Shopping',
          creditCardId: 'hdfc',
          date: DateTime(2026, 9, 5),
        ),
        payment('hdfc', 30000, date: DateTime(2026, 9, 20)),
      ]);
    });

    tearDown(() => hive.tearDown());

    test('the cash view counts the payment: the money left the account', () {
      final cash = repo.sumByType(start: start, end: end, cashOnly: true);
      expect(cash[TransactionType.expense], 32000,
          reason: 'groceries and the bill payment, not the TV swipe');
    });

    test('spending views count the TV once, not the payment as well', () {
      final all = repo.sumByType(start: start, end: end);
      expect(all[TransactionType.expense], 32000,
          reason: 'groceries and the TV');
      final byCategory = repo.categoryBreakdown(start: start, end: end);
      expect(byCategory.containsKey('Credit card bill'), isFalse);
      expect(byCategory['Shopping'], 30000);
    });
  });

  test('leaving Activity clears the search but keeps other filters', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final filter = container.read(transactionFilterProvider.notifier);
    filter.update(
      const TransactionFilter(
        type: TransactionType.expense,
        searchQuery: 'pizza',
      ),
    );
    filter.clearSearch();
    final now = container.read(transactionFilterProvider);
    expect(now.searchQuery, isNull);
    expect(now.type, TransactionType.expense);
  });
}

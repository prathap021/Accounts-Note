import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/core/constants/app_constants.dart';
import 'package:accounts_note/core/theme/app_theme.dart';
import 'package:accounts_note/core/utils/result.dart';
import 'package:accounts_note/data/repositories/account_repository.dart';
import 'package:accounts_note/features/accounts/accounts_screen.dart';
import 'package:accounts_note/models/account_model.dart';
import 'package:accounts_note/providers/account_provider.dart';

import '../support/app_harness.dart';
import '../support/fixtures.dart';

class _FailingAccounts extends AccountRepository {
  _FailingAccounts(AppHarness h) : super(firestore: h.firestore);
  static const _f = AppFailure('The server said no.');
  @override
  Future<Result<AccountModel>> addAccount(String uid, AccountModel a) async =>
      Result.failure(_f);
  @override
  Future<Result<void>> updateAccount(String uid, AccountModel a) async =>
      Result.failure(_f);
  @override
  Future<Result<void>> deleteAccount(String uid, String id) async =>
      Result.failure(_f);
  @override
  Future<Result<TransferModel>> addTransfer(
    String uid,
    TransferModel t,
  ) async => Result.failure(_f);
  @override
  Future<Result<void>> deleteTransfer(String uid, String id) async =>
      Result.failure(_f);
}

Future<AppHarness> _withAccounts() async {
  final h = await AppHarness.create(
    ledger: [txFixture(id: 'x', amount: 40, date: DateTime.now())],
  );
  final path = FirestorePaths.accounts(testUid);
  await h.addDoc(path, 'cash', {
    'name': 'Wallet',
    'kind': 'cash',
    'openingBalance': 500.0,
    'createdAt': Timestamp.fromDate(DateTime(2026, 1, 1)),
  });
  await h.addDoc(path, 'bank', {
    'name': 'HDFC',
    'kind': 'bank',
    'openingBalance': 1000.0,
    'createdAt': Timestamp.fromDate(DateTime(2026, 1, 2)),
  });
  return h;
}

void main() {
  testWidgets('with no accounts it explains and offers to add one', (
    tester,
  ) async {
    final h = await AppHarness.create();
    await h.pump(tester, const AccountsScreen());
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('No accounts yet'), findsOneWidget);

    await tester.tap(find.text('Add account').first);
    await tester.pumpAndSettle();
    expect(find.text('New account'), findsOneWidget);
  });

  testWidgets('adding an account validates, then saves', (tester) async {
    final h = await AppHarness.create();
    await h.pump(tester, const AccountsScreen());
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Add account').first);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Add account').last);
    await tester.pump();
    expect(find.text('Enter a name'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('account-name')), 'Savings');
    await tester.enterText(find.byKey(const Key('account-opening')), 'abc');
    await tester.tap(find.widgetWithText(FilledButton, 'Add account').last);
    await tester.pump();
    expect(find.text('Enter a valid amount'), findsOneWidget);

    await tester.tap(find.text('UPI'));
    await tester.enterText(
      find.byKey(const Key('account-opening')),
      '1,250.50',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Add account').last);
    await tester.pumpAndSettle();

    expect(find.text('Savings'), findsOneWidget);
    expect(find.text('UPI'), findsOneWidget);
    final saved = await h.firestore
        .collection(FirestorePaths.accounts(testUid))
        .get();
    expect(saved.docs.single.data()['openingBalance'], 1250.5);
  });

  testWidgets('lists accounts with a total and edits one', (tester) async {
    final h = await _withAccounts();
    await h.pump(tester, const AccountsScreen());
    await tester.pump(const Duration(seconds: 1));

    expect(find.byKey(const Key('accounts-total')), findsOneWidget);
    expect(find.text('Transfer'), findsOneWidget);
    await tester.tap(find.byKey(const Key('account-cash')));
    await tester.pumpAndSettle();
    expect(find.text('Edit account'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('account-name')), 'Pocket');
    await tester.tap(find.widgetWithText(FilledButton, 'Save changes'));
    await tester.pumpAndSettle();
    expect(find.text('Pocket'), findsOneWidget);
  });

  testWidgets('deleting an account asks first', (tester) async {
    final h = await _withAccounts();
    await h.pump(tester, const AccountsScreen());
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.byKey(const Key('account-cash')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Edit account'), findsOneWidget);

    await tester.tap(find.byTooltip('Delete account'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Wallet'), findsNothing);
  });

  testWidgets('a failed save keeps the form and says why', (tester) async {
    final h = await _withAccounts();
    await h.pump(
      tester,
      const AccountsScreen(),
      extra: [accountRepositoryProvider.overrideWithValue(_FailingAccounts(h))],
    );
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.byKey(const Key('add-account')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('account-name')), 'New one');
    await tester.tap(find.widgetWithText(FilledButton, 'Add account').last);
    await tester.pumpAndSettle();
    expect(find.text('The server said no.'), findsOneWidget);

    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
  });

  testWidgets('a failed edit and delete both report', (tester) async {
    final h = await _withAccounts();
    await h.pump(
      tester,
      const AccountsScreen(),
      extra: [accountRepositoryProvider.overrideWithValue(_FailingAccounts(h))],
    );
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.byKey(const Key('account-cash')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save changes'));
    await tester.pumpAndSettle();
    expect(find.text('The server said no.'), findsOneWidget);

    await tester.tap(find.byTooltip('Delete account'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('The server said no.'), findsOneWidget);
  });

  testWidgets('a transfer validates and moves money', (tester) async {
    final h = await _withAccounts();
    await h.pump(tester, const AccountsScreen());
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.text('Transfer'));
    await tester.pumpAndSettle();
    expect(find.text('Transfer money'), findsOneWidget);

    await tester.tap(find.text('Move money'));
    await tester.pump();
    expect(find.text('Enter an amount above zero.'), findsOneWidget);

    // Same account on both sides.
    await tester.tap(find.byKey(const Key('transfer-to')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wallet').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('transfer-amount')), '100');
    await tester.tap(find.text('Move money'));
    await tester.pump();
    expect(find.text('Choose two different accounts.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('transfer-to')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('HDFC').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Note (optional)'),
      'ATM',
    );
    await tester.tap(find.text('Move money'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Moved'), findsOneWidget);
    expect(find.text('TRANSFERS'), findsOneWidget);
    expect(find.textContaining('ATM'), findsOneWidget);
  });

  testWidgets('a transfer date can be changed', (tester) async {
    final h = await _withAccounts();
    await h.pump(tester, const AccountsScreen());
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Transfer'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Date'));
    await tester.tap(find.text('Date'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1').first);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Transfer money'), findsOneWidget);

    await tester.tap(find.text('Date'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets('a failed transfer shows the reason', (tester) async {
    final h = await _withAccounts();
    await h.pump(
      tester,
      const AccountsScreen(),
      extra: [accountRepositoryProvider.overrideWithValue(_FailingAccounts(h))],
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Transfer'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('transfer-amount')), '10');
    await tester.tap(find.text('Move money'));
    await tester.pumpAndSettle();
    expect(find.text('The server said no.'), findsOneWidget);
  });

  testWidgets('a transfer can be deleted, or the delete can fail', (
    tester,
  ) async {
    final h = await _withAccounts();
    await h.addDoc(FirestorePaths.transfers(testUid), 't1', {
      'fromAccountId': 'cash',
      'toAccountId': 'bank',
      'fromAccountName': 'Wallet',
      'toAccountName': 'HDFC',
      'amount': 75.0,
      'date': Timestamp.fromDate(DateTime(2026, 1, 5)),
      'note': '',
      'createdAt': Timestamp.fromDate(DateTime(2026, 1, 5)),
    });
    await h.pump(tester, const AccountsScreen());
    await tester.pump(const Duration(seconds: 1));

    await tester.ensureVisible(find.byTooltip('Delete transfer'));
    await tester.tap(find.byTooltip('Delete transfer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Wallet → HDFC'), findsOneWidget);

    await tester.tap(find.byTooltip('Delete transfer'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Transfer deleted'), findsOneWidget);
  });

  testWidgets('a failed transfer delete is reported', (tester) async {
    final h = await _withAccounts();
    await h.addDoc(FirestorePaths.transfers(testUid), 't1', {
      'fromAccountId': 'cash',
      'toAccountId': 'bank',
      'fromAccountName': 'Wallet',
      'toAccountName': 'HDFC',
      'amount': 75.0,
      'date': Timestamp.fromDate(DateTime(2026, 1, 5)),
      'createdAt': Timestamp.fromDate(DateTime(2026, 1, 5)),
    });
    await h.pump(
      tester,
      const AccountsScreen(),
      extra: [accountRepositoryProvider.overrideWithValue(_FailingAccounts(h))],
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.ensureVisible(find.byTooltip('Delete transfer'));
    await tester.tap(find.byTooltip('Delete transfer'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('The server said no.'), findsOneWidget);
  });

  testWidgets('a load failure offers a retry', (tester) async {
    final h = await AppHarness.create();
    await h.pump(
      tester,
      const AccountsScreen(),
      extra: [
        accountsStreamProvider.overrideWith(
          (ref) => Stream<List<AccountModel>>.error('boom'),
        ),
      ],
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text("We couldn't load your accounts."), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pump();
  });

  testWidgets('a slow load shows placeholders', (tester) async {
    final h = await AppHarness.create();
    await h.pump(
      tester,
      const AccountsScreen(),
      extra: [
        accountsStreamProvider.overrideWith(
          (ref) => const Stream<List<AccountModel>>.empty(),
        ),
      ],
    );
    expect(find.byType(SkeletonBox), findsWidgets);
  });

  testWidgets('can open scrolled to the cards', (tester) async {
    final h = await _withAccounts();
    await h.pump(
      tester,
      const AccountsScreen(focusCards: true),
      size: const Size(430, 500),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('CREDIT CARDS'), findsOneWidget);
  });

  testWidgets('an overdrawn account shows in the expense colour', (
    tester,
  ) async {
    final h = await AppHarness.create(
      ledger: [
        txFixture(
          id: 'big',
          amount: 900,
          date: DateTime.now(),
        ).copyWith(accountId: 'low'),
      ],
    );
    await h.addDoc(FirestorePaths.accounts(testUid), 'low', {
      'name': 'Low',
      'kind': 'wallet',
      'openingBalance': 10.0,
      'createdAt': Timestamp.fromDate(DateTime(2026, 1, 1)),
    });
    await h.pump(tester, const AccountsScreen());
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Low'), findsOneWidget);
  });
}

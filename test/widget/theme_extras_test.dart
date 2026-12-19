// ignore_for_file: prefer_const_constructors
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/core/constants/app_constants.dart';
import 'package:accounts_note/core/theme/app_theme.dart';
import 'package:accounts_note/data/repositories/feedback_repository.dart';
import 'package:accounts_note/data/repositories/recurring_repository.dart';
import 'package:accounts_note/models/recurring_rule.dart';

import '../support/fixtures.dart';

void main() {
  test('tile colours are stable per key and come from the palette', () {
    final a = AppColors.tileColorFor('Groceries');
    expect(a, AppColors.tileColorFor('Groceries'));
    expect(AppColors.tilePalette, contains(a));
    expect(AppColors.tileColorFor(''), isIn(AppColors.tilePalette));
  });

  for (final theme in [AppTheme.light(), AppTheme.dark()]) {
    testWidgets(
      'navigation, switches and the hero card in ${theme.brightness}',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: Column(
                children: const <Widget>[
                  Switch(value: true, onChanged: null),
                  Switch(value: false, onChanged: null),
                  BalanceHeroCard(
                    label: 'SEPTEMBER',
                    amount: '₹1.00',
                    periodLabel: 'This month',
                    isPositive: false,
                    footer: Text('footer here'),
                  ),
                ],
              ),
              bottomNavigationBar: NavigationBar(
                selectedIndex: 0,
                destinations: [
                  NavigationDestination(icon: Icon(Icons.home), label: 'Home'),
                  NavigationDestination(icon: Icon(Icons.list), label: 'List'),
                ],
              ),
            ),
          ),
        );
        expect(find.text('This month'), findsOneWidget);
        expect(find.text('footer here'), findsOneWidget);
        expect(find.text('Home'), findsOneWidget);
      },
    );
  }

  group('RecurringRepository', () {
    late FakeFirebaseFirestore fs;
    late RecurringRepository repo;
    setUp(() {
      fs = FakeFirebaseFirestore();
      repo = RecurringRepository(firestore: fs);
    });

    RecurringRule rule(String id, {bool active = true}) => RecurringRule(
      id: id,
      type: TransactionType.expense,
      amount: 10,
      categoryId: 'c',
      categoryName: 'Rent',
      frequency: RecurrenceFrequency.monthly,
      startDate: DateTime(2026, 1, 1),
      createdAt: DateTime(2026, 1, 1),
      active: active,
    );

    test('saves, lists active ones, and deletes', () async {
      expect(repo.newId(testUid), isNotEmpty);
      expect((await repo.save(testUid, rule('a'))).isSuccess, isTrue);
      expect(
        (await repo.save(testUid, rule('b', active: false))).isSuccess,
        isTrue,
      );
      expect((await repo.fetchActive(testUid)).map((r) => r.id), ['a']);
      expect(
        (await repo.watch(testUid).first).map((r) => r.id),
        containsAll(['a', 'b']),
      );
      expect((await repo.delete(testUid, 'a')).isSuccess, isTrue);
      expect((await repo.fetchActive(testUid)), isEmpty);
    });
  });

  group('FeedbackRepository', () {
    test('writes the message with its context', () async {
      final fs = FakeFirebaseFirestore();
      final repo = FeedbackRepository(firestore: fs);
      final r = await repo.send(
        uid: testUid,
        type: FeedbackType.bug,
        message: '  it broke when I tapped save  ',
        appVersion: '1.0.0+1',
        platform: 'android',
        email: 'a@b.co',
      );
      expect(r.isSuccess, isTrue);
      final doc = (await fs.collection('feedback').get()).docs.single;
      expect(doc['message'], 'it broke when I tapped save');
      expect(doc['email'], 'a@b.co');
    });

    test('too short and too long messages', () async {
      final fs = FakeFirebaseFirestore();
      final repo = FeedbackRepository(firestore: fs);
      final short = await repo.send(
        uid: testUid,
        type: FeedbackType.idea,
        message: 'hi',
        appVersion: '1',
        platform: 'ios',
      );
      expect(short.isSuccess, isFalse);
      final long = await repo.send(
        uid: testUid,
        type: FeedbackType.other,
        message: 'x' * 3000,
        appVersion: '1',
        platform: 'ios',
      );
      expect(long.isSuccess, isTrue);
      final doc = (await fs.collection('feedback').get()).docs.single;
      expect((doc['message'] as String).length, FeedbackRepository.maxLength);
      expect(doc.data().containsKey('email'), isFalse);
    });
  });
}

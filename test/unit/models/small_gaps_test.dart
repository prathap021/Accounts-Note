import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/core/constants/app_constants.dart';
import 'package:accounts_note/core/utils/money_month.dart';
import 'package:accounts_note/core/utils/result.dart';
import 'package:accounts_note/models/app_user_model.dart';
import 'package:accounts_note/models/budget_model.dart';
import 'package:accounts_note/models/category_model.dart';
import 'package:accounts_note/models/daily_usage.dart';
import 'package:accounts_note/providers/app_lock_provider.dart';

void main() {
  final when = DateTime(2026, 5, 1);

  test('AppUserModel.copyWith replaces each field and keeps the rest', () {
    final u = AppUserModel(uid: 'u', email: 'e@x.com', createdAt: when);
    final c = u.copyWith(
      displayName: 'N',
      photoUrl: 'p',
      currency: 'USD',
      themeMode: 'dark',
      financialMonthStartDay: 5,
    );
    expect(c.displayName, 'N');
    expect(c.photoUrl, 'p');
    expect(c.currency, 'USD');
    expect(c.themeMode, 'dark');
    expect(c.financialMonthStartDay, 5);
    expect(c.email, 'e@x.com');
    expect(c.createdAt, when);
  });

  test('CategoryModel copyWith, equality and props', () {
    final a = CategoryModel(
      id: 'c',
      name: 'Food',
      icon: 'x',
      color: 1,
      type: TransactionType.expense,
      createdAt: when,
    );
    final b = a.copyWith(name: 'Fuel', icon: 'y', color: 2, isArchived: true);
    expect(b.name, 'Fuel');
    expect(b.icon, 'y');
    expect(b.color, 2);
    expect(b.isArchived, isTrue);
    expect(a, isNot(b));
    expect(a, a.copyWith());
    expect(a.props, contains('Food'));
  });

  test('BudgetModel props drive equality', () {
    final a = BudgetModel(
      id: 'b',
      period: '2026-05',
      limit: 10,
      createdAt: when,
    );
    final b = BudgetModel(
      id: 'b',
      period: '2026-05',
      limit: 10,
      createdAt: when,
    );
    expect(a, b);
    expect(a.props, contains('2026-05'));
  });

  test('DailyUsage counts per type', () {
    const u = DailyUsage(day: '2026-05-01', income: 2, expense: 3);
    expect(u.countFor(TransactionType.income), 2);
    expect(u.countFor(TransactionType.expense), 3);
    expect(u.total, 5);
  });

  test('MoneyMonth equality and hash', () {
    final a = MoneyMonth.containing(when, 5);
    final b = MoneyMonth.containing(when, 5);
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a, isNot(MoneyMonth.containing(when)));
  });

  test('AppFailure toString names code and message', () {
    expect(
      const AppFailure('boom', code: 'c').toString(),
      'AppFailure(code: c, message: boom)',
    );
  });

  test('Result.when picks the matching branch', () {
    final r = Result<int>.failure(const AppFailure('x'));
    expect(r.when(success: (_) => 'ok', failure: (f) => f.message), 'x');
  });

  test(
    'device biometrics fall back to false when the plugin is absent',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final b = DeviceBiometricUnlock();
      expect(await b.isAvailable(), isFalse);
      expect(await b.authenticate(), isFalse);
    },
  );
}

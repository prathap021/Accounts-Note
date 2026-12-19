import 'package:material_ui/material_ui.dart' show TimeOfDay;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/core/constants/app_constants.dart';
import 'package:accounts_note/core/services/notifications.dart'
    show BillReminder;
import 'package:accounts_note/data/repositories/recurring_repository.dart';
import 'package:accounts_note/models/recurring_rule.dart';
import 'package:accounts_note/providers/automation_provider.dart';

import '../../support/app_harness.dart';
import '../../support/fake_notifications.dart';
import '../../support/fixtures.dart';

RecurringRule _rule(
  String id, {
  TransactionType type = TransactionType.expense,
  String? note,
  DateTime? end,
}) => RecurringRule(
  id: id,
  type: type,
  amount: 100,
  categoryId: 'c',
  categoryName: 'Rent',
  note: note,
  frequency: RecurrenceFrequency.monthly,
  startDate: DateTime.now().add(const Duration(days: 20)),
  endDate: end,
  createdAt: DateTime(2026, 1, 1),
);

void main() {
  late AppHarness h;
  late FakeNotifications notes;
  late RecurringRepository repo;

  ProviderContainer container({String? uid = testUid}) {
    final c = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        ...h.overridesFor(uid: uid),
        recurringRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  setUp(() async {
    h = await AppHarness.create();
    notes = h.notifications;
    repo = RecurringRepository(firestore: h.firestore);
  });

  test('budget alerts and bill reminders can be switched', () async {
    final c = container();
    final n = c.read(notificationSettingsProvider.notifier);
    await n.setBudgetAlerts(false);
    expect(c.read(notificationSettingsProvider).budgetAlerts, isFalse);
    await n.setBudgetAlerts(true);
    expect(c.read(notificationSettingsProvider).budgetAlerts, isTrue);

    await repo.save(testUid, _rule('r1', note: 'Flat'));
    await repo.save(testUid, _rule('r2'));
    await repo.save(testUid, _rule('r3', type: TransactionType.income));
    await repo.save(
      testUid,
      _rule('r4', end: DateTime.now().subtract(const Duration(days: 1))),
    );
    await n.setBillReminders(true);
    expect(notes.bills.map((b) => b.title), hasLength(2));
    expect(notes.bills.any((b) => b.title.startsWith('Flat')), isTrue);
    expect(notes.bills.any((b) => b.title.startsWith('Rent')), isTrue);

    await n.setBillReminders(false);
    expect(notes.bills, isEmpty);
  });

  test('bill reminders are cleared when signed out', () async {
    final c = container(uid: null);
    notes.bills = [
      BillReminder(id: 1, at: DateTime(2030), title: 't', body: 'b'),
    ];
    await c.read(recurringRunnerProvider).scheduleBillReminders();
    expect(notes.bills, isEmpty);
  });

  test('reapply restores the daily reminder only when it is on', () async {
    final c = container();
    final n = c.read(notificationSettingsProvider.notifier);
    await n.reapply();
    expect(notes.dailyAt, isNull);
    await n.setDailyReminder(true, at: const TimeOfDay(hour: 8, minute: 15));
    notes.dailyAt = null;
    await n.reapply();
    expect(notes.dailyAt, const TimeOfDay(hour: 8, minute: 15));
  });

  test('the rules stream follows the signed-in user', () async {
    await repo.save(testUid, _rule('r1'));
    final c = container();
    c.listen(recurringRulesProvider, (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(c.read(recurringRulesProvider).asData?.value.map((r) => r.id), [
      'r1',
    ]);
    final out = container(uid: null);
    out.listen(recurringRulesProvider, (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(out.read(recurringRulesProvider).asData?.value, isEmpty);
  });

  test('the runner does nothing signed out', () async {
    final c = container(uid: null);
    expect(await c.read(recurringRunnerProvider).run(), 0);
  });
}

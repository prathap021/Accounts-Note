import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/core/constants/app_constants.dart';
import 'package:patrol/patrol.dart';

import 'support/steps.dart';
import 'support/test_app.dart';

ThemeMode _themeMode(PatrolIntegrationTester $) =>
    $.tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode!;

void main() {
  patrolTest('changing the currency reformats every amount', ($) async {
    await launchSignedIn(
      $,
      seed: (backend, user) async {
        await backend.seedTransaction(
          user.uid,
          id: 'pay',
          type: TransactionType.income,
          amount: 1200,
          category: 'Salary',
        );
      },
    );
    await $(balance(1200)).waitUntilVisible();

    await $.openSettings();
    await $('Currency').tap();
    await $.sheet.$('US Dollar').tap();
    expect(
      $('US Dollar · \$'),
      findsOneWidget,
      reason: 'shown as the current choice',
    );

    await $.leaveSettings();
    await $(balance(1200, currency: 'USD')).waitUntilVisible();
    expect($(balance(1200)), findsNothing);
  });

  patrolTest('the chosen appearance applies at once and survives a restart', (
    $,
  ) async {
    final (backend, _) = await launchSignedIn($);
    expect(_themeMode($), ThemeMode.system);

    await $.openSettings();
    final appearance = $('Appearance');
    await $.reveal(appearance, scrollIn: find.byType(Scrollable).first);
    await appearance.tap();
    await $.sheet.$('Dark').tap();
    expect(_themeMode($), ThemeMode.dark);

    await restartApp($, backend);
    await $.expectDashboard();
    expect(_themeMode($), ThemeMode.dark);
  });

  patrolTest('editing the display name updates the greeting', ($) async {
    await launchSignedIn($);
    expect($('Asha Rao'), findsOneWidget);

    await $.openSettings();
    await $('Edit name').tap();
    await $.typeInto($.dialog.$(TextField), 'Asha R.');
    await $.dialog.$('Save').tap();
    await $('Asha R.').waitUntilVisible();
    expect(
      $('Profile & settings'),
      findsOneWidget,
      reason: 'saving reloads the user; that must not reset navigation',
    );

    await $.leaveSettings();
    await $('Asha R.').waitUntilVisible();
    expect($('Asha Rao'), findsNothing);
  });

  patrolTest(
    'logging out clears the device, and signing back in restores from the cloud',
    ($) async {
      final (backend, user) = await launchSignedIn($);
      await $.addTransaction(
        type: TransactionType.expense,
        amount: 340,
        category: 'Bills',
        note: 'Electricity',
      );
      await $.eventually(
        () async => (await backend.cloudTransactions(user.uid)).length == 1,
      );

      await $.openSettings();
      await $('Log out').scrollTo();
      await $('Log out').tap();
      await $('Log out?').waitUntilVisible();
      await $.dialog.$('Log out').tap();

      await $('Continue with Email').waitUntilVisible();

      await $.signInWithEmail(user.email, testPassword);
      await $.expectDashboard();
      await $('Electricity').scrollTo();
      expect(
        $(balance(-340)),
        findsOneWidget,
        reason: 'the ledger is rebuilt from the cloud',
      );
    },
  );

  patrolTest('every Play currency can be found and used, with its own format', (
    $,
  ) async {
    await launchSignedIn(
      $,
      seed: (backend, user) async {
        await backend.seedTransaction(
          user.uid,
          id: 'pay',
          type: TransactionType.income,
          amount: 1500,
          category: 'Salary',
        );
      },
    );
    await $(balance(1500)).waitUntilVisible();

    await $.openSettings();
    await $('Currency').tap();
    await $('Suggested').waitUntilVisible();
    expect($('All currencies'), findsOneWidget);

    await $.sheet.$(TextField).enterText('yen');
    await $.hideKeyboard();
    await $.sheet.$('Japanese Yen').tap();
    await $('Japanese Yen · ¥').waitUntilVisible();

    await $.leaveSettings();
    // The yen has no minor units, so no ".00".
    await $(balance(1500, currency: 'JPY')).waitUntilVisible();
    expect(balance(1500, currency: 'JPY'), '¥ 1,500');
  });

  patrolTest('About offers rating, feedback and the policies', ($) async {
    await launchSignedIn($);
    await $.openSettings();

    final rate = $('Rate Accounts Note');
    await $.reveal(rate, scrollIn: find.byType(Scrollable).first);
    expect($('Leave a review on Google Play'), findsOneWidget);
    for (final row in ['Send feedback', 'Privacy policy', 'Terms of use']) {
      await $.reveal($(row), scrollIn: find.byType(Scrollable).first);
    }
    // Updates come from Google Play on their own; the app offers a restart
    // when one has downloaded.
    expect($('Check for updates'), findsNothing);
  });
}

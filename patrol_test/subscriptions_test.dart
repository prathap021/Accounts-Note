import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/core/constants/app_constants.dart';
import 'package:accounts_note/models/daily_usage.dart';
import 'package:accounts_note/models/subscription_plan.dart';
import 'package:patrol/patrol.dart';

import 'support/steps.dart';
import 'support/test_app.dart';

extension on FakeBackend {
  /// Today's server count, as if entries had already been uploaded from this
  /// or another device.
  Future<void> seedUsage(String uid, {int income = 0, int expense = 0}) =>
      firestore.doc(FirestorePaths.usageDay(uid, todayKey())).set({
        'income': income,
        'expense': expense,
        'lastTxId': 'seeded',
      });
}

extension on PatrolIntegrationTester {
  Future<void> openPlans() async {
    await openSettings();
    // The plan lives on the profile card at the top of Settings.
    final tile = this(const Key('profile-plan'));
    await reveal(tile, scrollIn: find.byType(Scrollable).first);
    await tile.tap();
    await this('PLANS').waitUntilVisible();
  }

  /// Back to the status card at the top of the plan screen. The list is
  /// lazy, so once scrolled past, the card is not built to scroll to.
  Future<void> scrollPlansToTop() async {
    await tester.fling(
      find.byType(Scrollable).first,
      const Offset(0, 3000),
      3000,
    );
    await pumpAndTrySettle();
    await this('CURRENT PLAN').waitUntilVisible();
  }

  PatrolFinder plan(SubscriptionPlan p) => this(Key('plan-${p.name}'));

  /// Scrolls the plan card into view and taps its button.
  Future<void> tapPlanButton(SubscriptionPlan p, String label) async {
    final button = plan(p).$(label);
    await reveal(button, scrollIn: find.byType(Scrollable).first);
    await button.tap();
  }

  /// Taps Add and picks [type] in the "What would you like to add?" sheet.
  Future<void> startAdding(TransactionType type) async {
    await hideKeyboard();
    await this(FloatingActionButton).$('Add').tap();
    await sheet.$(type == TransactionType.income ? 'Income' : 'Expense').tap();
  }
}

void main() {
  patrolTest(
    'a free user gets 20 a day in any mix, then is offered the plans',
    ($) async {
      await launchSignedIn(
        $,
        seed: (backend, user) =>
            backend.seedUsage(user.uid, income: 11, expense: 8),
      );

      // The 20th of the day still goes in, whatever its type.
      await $.addTransaction(
        type: TransactionType.expense,
        amount: 450,
        category: 'Food',
      );
      await $.dismissSnackBars();

      // The 21st is stopped before the form even opens.
      await $.startAdding(TransactionType.income);
      await $('Daily limit reached').waitUntilVisible();
      expect(
        $(
          RegExp(
            r"You've added 20 of 20 entries today \(income and expense "
            r'together\) on the Free plan\. Upgrade for up to 60 a day',
          ),
        ),
        findsOneWidget,
      );
      expect($('Add income'), findsNothing);

      // One allowance: expenses are stopped too.
      await $('Not now').tap();
      await $.startAdding(TransactionType.expense);
      await $('Daily limit reached').waitUntilVisible();

      // The upgrade path, from the prompt to a plan that lets it through.
      await $('See plans').tap();
      await $('PLANS').waitUntilVisible();
      await $.tapPlanButton(SubscriptionPlan.premium, 'Subscribe');
      await $("You're on Premium. Thank you!").waitUntilVisible();
      await $.goBack();

      await $.addTransaction(
        type: TransactionType.expense,
        amount: 120,
        category: 'Transport',
      );
    },
  );

  patrolTest(
    'the plan screen shows the plan, the current status and today\'s use',
    ($) async {
      final (backend, _) = await launchSignedIn(
        $,
        seed: (backend, user) =>
            backend.seedUsage(user.uid, income: 2, expense: 5),
      );

      await $.openPlans();
      expect($('Free'), findsOneWidget);
      expect($('No subscription'), findsOneWidget);
      expect($('7 of 20'), findsOneWidget);
      expect($('2 income · 5 expense'), findsOneWidget);

      // One paid plan: \$1 a month.
      final p = SubscriptionPlan.premium;
      await $.reveal($.plan(p), scrollIn: find.byType(Scrollable).first);
      expect($.plan(p).$('\$1.00'), findsOneWidget);
      expect($.plan(p).$('1,800 transactions a month'), findsOneWidget);
      expect($.plan(p).$('Income or expense, in any mix'), findsOneWidget);
      expect($(const Key('plan-basic')), findsNothing);
      expect($(const Key('plan-standard')), findsNothing);

      await $.tapPlanButton(SubscriptionPlan.premium, 'Subscribe');
      await $("You're on Premium. Thank you!").waitUntilVisible();
      expect(backend.store.bought, ['accounts_note_premium_monthly']);
      expect(
        backend.store.completed,
        hasLength(1),
        reason: 'acknowledged to the store once verified',
      );
      await $.scrollPlansToTop();
      expect($(RegExp(r'^Renews on ')), findsOneWidget);
      expect($('7 of 60'), findsOneWidget);

      // The profile card now names the plan.
      await $.goBack();
      await $('Premium plan').waitUntilVisible();
      expect($('1,800 entries a month'), findsOneWidget);
    },
  );

  patrolTest('switching to yearly replaces the monthly plan in the store', (
    $,
  ) async {
    final (backend, _) = await launchSignedIn(
      $,
      seed: (backend, user) async {
        await backend.subscriptions.grant(user.uid, SubscriptionPlan.premium);
        backend.store.own(SubscriptionPlan.premium);
      },
    );

    await $.openPlans();
    await $.reveal(
      $.plan(SubscriptionPlan.premium).$('Current plan'),
      scrollIn: find.byType(Scrollable).first,
    );
    await $.scrollPlansToTop();
    await $('Yearly · 2 months free').tap();
    await $.tapPlanButton(SubscriptionPlan.premium, 'Switch to yearly');
    await $("You're on Premium. Thank you!").waitUntilVisible();

    expect(backend.store.bought, ['accounts_note_premium_yearly']);
    expect(
      backend.store.replaced.single?.productId,
      'accounts_note_premium_monthly',
      reason: 'Google Play switches the plan in place',
    );
    await $.reveal(
      $.plan(SubscriptionPlan.premium).$('Current plan'),
      scrollIn: find.byType(Scrollable).first,
    );
  });

  patrolTest('restore brings back a subscription after a reinstall', ($) async {
    final (backend, _) = await launchSignedIn(
      $,
      seed: (backend, user) async =>
          backend.store.own(SubscriptionPlan.premium),
    );

    await $.openPlans();
    expect($('Free'), findsOneWidget);
    final restore = $('Restore purchases');
    await $.reveal(restore, scrollIn: find.byType(Scrollable).first);
    await restore.tap();

    await $('Subscription restored.').waitUntilVisible();
    expect(
      backend.subscriptions.verified.single.productId,
      'accounts_note_premium_monthly',
    );
    await $.scrollPlansToTop();
    expect($('Premium'), findsWidgets);
    expect($(RegExp(r'^Renews on ')), findsOneWidget);
  });

  patrolTest(
    'a cancelled subscription keeps its limits until the month is up',
    ($) async {
      await launchSignedIn(
        $,
        seed: (backend, user) async {
          await backend.subscriptions.grant(
            user.uid,
            SubscriptionPlan.premium,
            status: 'canceled',
            autoRenewing: false,
          );
          await backend.seedUsage(user.uid, expense: 20);
        },
      );

      // Past the free limit, but the paid month is not over.
      await $.addTransaction(
        type: TransactionType.expense,
        amount: 99,
        category: 'Food',
      );

      await $.openPlans();
      expect($(RegExp(r'^Cancelled · Premium until ')), findsOneWidget);
      expect($('21 of 60'), findsOneWidget);
    },
  );

  patrolTest('the plan can be bought yearly, two months free', ($) async {
    final (backend, _) = await launchSignedIn($);
    await $.openPlans();

    await $('Yearly · 2 months free').tap();
    final p = SubscriptionPlan.premium;
    await $.reveal($.plan(p), scrollIn: find.byType(Scrollable).first);
    expect($.plan(p).$('\$10.00'), findsOneWidget);
    expect($.plan(p).$(' / year'), findsOneWidget);
    expect($.plan(p).$('Save \$2.00 a year'), findsOneWidget);

    await $.tapPlanButton(p, 'Subscribe');
    await $("You're on Premium. Thank you!").waitUntilVisible();
    expect(backend.store.bought, ['accounts_note_premium_yearly']);

    await $.scrollPlansToTop();
    await $('Monthly').tap();
    await $.reveal(
      $.plan(p).$('Switch to monthly'),
      scrollIn: find.byType(Scrollable).first,
    );
  });
}

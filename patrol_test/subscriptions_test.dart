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

  /// Every entry ever added, which is what the Free plan counts.
  Future<void> seedLifetime(String uid, {int income = 0, int expense = 0}) =>
      firestore.doc(FirestorePaths.usageLifetime(uid)).set({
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
    'a free user gets 30 entries in any mix, then is offered the plans',
    ($) async {
      await launchSignedIn(
        $,
        seed: (backend, user) =>
            backend.seedLifetime(user.uid, income: 17, expense: 12),
      );

      // The 30th still goes in, whatever its type.
      await $.addTransaction(
        type: TransactionType.expense,
        amount: 450,
        category: 'Food',
      );
      await $.dismissSnackBars();

      // The 31st is stopped before the form even opens.
      await $.startAdding(TransactionType.income);
      await $('Free entries used up').waitUntilVisible();
      expect(
        $(
          RegExp(
            r"You've added all 30 free entries \(income and expense "
            r'together\)\. Upgrade to Premium to keep adding, up to 60 a day',
          ),
        ),
        findsOneWidget,
      );
      expect($('Add income'), findsNothing);

      // One allowance: expenses are stopped too.
      await $('Not now').tap();
      await $.startAdding(TransactionType.expense);
      await $('Free entries used up').waitUntilVisible();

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
    'the plan screen shows the plan, the current status and what is used',
    ($) async {
      final (backend, _) = await launchSignedIn(
        $,
        seed: (backend, user) async {
          await backend.seedLifetime(user.uid, income: 6, expense: 12);
          await backend.seedUsage(user.uid, income: 2, expense: 5);
        },
      );

      await $.openPlans();
      expect($('Free'), findsOneWidget);
      expect($('No subscription'), findsOneWidget);
      // Free counts every entry ever added, not today's.
      expect($('18 of 30'), findsOneWidget);
      expect($('6 income · 12 expense'), findsOneWidget);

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
      // Premium counts today's.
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
    await $('Yearly').tap();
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

  patrolTest(
    'after a reinstall, subscribing again gives back the plan the store holds',
    ($) async {
      final (backend, _) = await launchSignedIn(
        $,
        seed: (backend, user) async {
          backend.store.own(SubscriptionPlan.premium);
          // What Google Play answers when the account already subscribes.
          backend.store.failWithoutProduct = true;
        },
      );

      await $.openPlans();
      expect($('Free'), findsOneWidget);
      await $.tapPlanButton(SubscriptionPlan.premium, 'Subscribe');

      await $("You're on Premium. Thank you!").waitUntilVisible();
      expect(
        backend.subscriptions.verified.single.productId,
        'accounts_note_premium_monthly',
      );
      await $.scrollPlansToTop();
      expect($('Premium'), findsWidgets);
      expect($(RegExp(r'^Renews on ')), findsOneWidget);
    },
  );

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
          await backend.seedLifetime(user.uid, expense: 30);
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

  patrolTest('the plan can be bought yearly', ($) async {
    final (backend, _) = await launchSignedIn($);
    await $.openPlans();

    await $('Yearly').tap();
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

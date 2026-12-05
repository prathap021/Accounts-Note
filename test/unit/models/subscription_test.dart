import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/data/subscriptions/subscription_store.dart';
import 'package:accounts_note/models/app_user_model.dart';
import 'package:accounts_note/models/subscription_plan.dart';
import 'package:accounts_note/models/subscription_status.dart';

void main() {
  final now = DateTime(2026, 11, 7, 12);

  group('SubscriptionPlan', () {
    test('daily limits match the published plans', () {
      final table = {
        for (final p in SubscriptionPlan.values)
          p: (p.priceLabel, p.dailyLimit),
      };
      expect(table, {
        SubscriptionPlan.free: ('\$0', 20),
        SubscriptionPlan.basic: ('\$0.99', 50),
        SubscriptionPlan.standard: ('\$1.99', 100),
        SubscriptionPlan.premium: ('\$2.99', 300),
      });
      expect(
        [for (final p in SubscriptionPlan.values) p.inrPriceLabel],
        ['₹0', '₹49', '₹99', '₹199'],
      );
    });

    test('plans are shown as a month of the daily cap', () {
      expect(SubscriptionPlan.free.monthlyLimit, 600);
      expect(SubscriptionPlan.basic.monthlyLimit, 1500);
      expect(SubscriptionPlan.standard.monthlyLimit, 3000);
      expect(SubscriptionPlan.premium.monthlyLimit, 9000);
    });

    test('the free plan covers everyday personal use', () {
      expect(SubscriptionPlan.free.dailyLimit, greaterThanOrEqualTo(20),
          reason: 'a handful a day, with room to catch up a missed day');
    });

    test('store product ids map back to their plans', () {
      expect(SubscriptionPlan.productIds, {
        'accounts_note_basic_monthly',
        'accounts_note_standard_monthly',
        'accounts_note_premium_monthly',
        'accounts_note_basic_yearly',
        'accounts_note_standard_yearly',
        'accounts_note_premium_yearly',
      });
      for (final p in SubscriptionPlan.paid) {
        expect(SubscriptionPlan.fromProductId(p.productId), p);
        expect(SubscriptionPlan.fromProductId(p.yearlyProductId), p);
        expect(SubscriptionPlan.periodOf(p.productId), BillingPeriod.monthly);
        expect(
          SubscriptionPlan.periodOf(p.yearlyProductId),
          BillingPeriod.yearly,
        );
      }
      expect(SubscriptionPlan.fromProductId('something_else'), isNull);
    });

    test('a year costs about eight months, a saving of over 30%', () {
      double amount(String label) =>
          double.parse(label.replaceAll(RegExp(r'[^0-9.]'), ''));
      for (final (plan, usd, inr, usdSave, inrSave) in [
        (SubscriptionPlan.basic, '\$7.99', '₹399', '\$3.89', '₹189'),
        (SubscriptionPlan.standard, '\$15.99', '₹799', '\$7.89', '₹389'),
        (SubscriptionPlan.premium, '\$23.99', '₹1,499', '\$11.89', '₹889'),
      ]) {
        expect(plan.listPrice('USD', BillingPeriod.yearly), usd);
        expect(plan.listPrice('INR', BillingPeriod.yearly), inr);
        expect(plan.listYearlySaving('USD'), usdSave);
        expect(plan.listYearlySaving('INR'), inrSave);

        // The stated saving is exactly twelve months less the year, and
        // over 30% of it, in both currencies.
        for (final c in ['USD', 'INR']) {
          final monthly12 = amount(plan.listPrice(c)) * 12;
          final yearly = amount(plan.listPrice(c, BillingPeriod.yearly));
          expect(amount(plan.listYearlySaving(c)),
              closeTo(monthly12 - yearly, 0.001), reason: '$plan $c');
          expect((monthly12 - yearly) / monthly12, greaterThan(0.30),
              reason: '$plan $c');
        }
      }
      expect(SubscriptionPlan.yearlySaving('INR'), 'over 30%');
    });

    test('plans are ordered cheapest first', () {
      expect(
        SubscriptionPlan.premium.isHigherThan(SubscriptionPlan.basic),
        isTrue,
      );
      expect(
        SubscriptionPlan.basic.isHigherThan(SubscriptionPlan.standard),
        isFalse,
      );
      expect(
        SubscriptionPlan.basic.isHigherThan(SubscriptionPlan.free),
        isTrue,
      );
    });
  });

  group('SubscriptionStatus.effectivePlan', () {
    SubscriptionStatus status(SubscriptionState state, {int days = 10}) =>
        SubscriptionStatus(
          plan: SubscriptionPlan.standard,
          state: state,
          expiresAt: now.add(Duration(days: days)),
          autoRenewing: state == SubscriptionState.active,
          platform: 'android',
        );

    test('active, grace and cancelled-but-paid keep the plan', () {
      for (final s in [
        SubscriptionState.active,
        SubscriptionState.grace,
        SubscriptionState.canceled,
      ]) {
        expect(
          status(s).effectivePlan(now),
          SubscriptionPlan.standard,
          reason: s.name,
        );
      }
    });

    test('on hold, paused and expired fall back to free at once', () {
      for (final s in [
        SubscriptionState.onHold,
        SubscriptionState.paused,
        SubscriptionState.expired,
      ]) {
        expect(
          status(s).effectivePlan(now),
          SubscriptionPlan.free,
          reason: s.name,
        );
      }
    });

    test('the plan ends when the paid period does', () {
      final lapsed = status(SubscriptionState.active, days: -1);
      expect(lapsed.effectivePlan(now), SubscriptionPlan.free);
      expect(
        lapsed.needsRefresh(now),
        isTrue,
        reason: 'the store may have renewed it without telling us',
      );
      expect(status(SubscriptionState.active).needsRefresh(now), isFalse);
    });

    test('no subscription is the free plan', () {
      expect(SubscriptionStatus.none.effectivePlan(now), SubscriptionPlan.free);
      expect(SubscriptionStatus.none.needsRefresh(now), isFalse);
    });
  });

  group('reading the profile', () {
    test('subscription fields written by the backend are parsed', () {
      final s = SubscriptionStatus.fromUserData({
        'subscriptionPlan': 'premium',
        'subscriptionStatus': 'on_hold',
        'subscriptionExpiresAt': Timestamp.fromDate(now),
        'subscriptionAutoRenewing': true,
        'subscriptionPlatform': 'ios',
        'subscriptionProductId': 'accounts_note_premium_monthly',
      });
      expect(s.plan, SubscriptionPlan.premium);
      expect(s.state, SubscriptionState.onHold);
      expect(s.expiresAt, now);
      expect(s.autoRenewing, isTrue);
      expect(s.platform, 'ios');
    });

    test('an old one-off contribution field never grants a plan', () {
      final s = SubscriptionStatus.fromUserData({
        'hasContributed': true,
        'subscriptionStatus': 'active',
      });
      expect(s, SubscriptionStatus.none);
    });

    test('the app never writes subscription fields itself', () {
      final user = AppUserModel(
        uid: 'u',
        createdAt: now,
        subscription: SubscriptionStatus(
          plan: SubscriptionPlan.premium,
          state: SubscriptionState.active,
          expiresAt: now,
        ),
      );
      expect(
        user.toMap().keys.where((k) => k.startsWith('subscription')),
        isEmpty,
        reason: 'the security rules refuse them from the app',
      );
    });
  });

  test('the App Store account tag matches the one the backend derives', () {
    // functions/src/subscriptions.ts uuidV5("accountsnote:user-1"), and
    // Python's uuid.uuid5(NAMESPACE_URL, "accountsnote:user-1").
    expect(
      appAccountTokenFor('user-1'),
      '534f3aaa-de83-54d0-bd96-e73beb8ec316',
    );
  });
}

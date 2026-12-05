import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/data/subscriptions/subscription_store.dart';
import 'package:accounts_note/models/app_user_model.dart';
import 'package:accounts_note/models/subscription_plan.dart';
import 'package:accounts_note/models/subscription_status.dart';

void main() {
  final now = DateTime(2026, 11, 7, 12);

  group('SubscriptionPlan', () {
    test('one paid plan: \$1 a month or \$10 a year', () {
      expect(SubscriptionPlan.values, [
        SubscriptionPlan.free,
        SubscriptionPlan.premium,
      ]);
      expect(SubscriptionPlan.paid, [SubscriptionPlan.premium]);
      final table = {
        for (final p in SubscriptionPlan.values)
          p: (p.priceLabel, p.yearlyPriceLabel, p.dailyLimit),
      };
      expect(table, {
        SubscriptionPlan.free: ('\$0', '\$0', 20),
        SubscriptionPlan.premium: ('\$1', '\$10', 300),
      });
      expect(
        [for (final p in SubscriptionPlan.values) p.inrPriceLabel],
        ['₹0', '₹90'],
      );
    });

    test('plans are shown as a month of the daily cap', () {
      expect(SubscriptionPlan.free.monthlyLimit, 600);
      expect(SubscriptionPlan.premium.monthlyLimit, 9000);
    });

    test('the free plan covers everyday personal use', () {
      expect(SubscriptionPlan.free.dailyLimit, greaterThanOrEqualTo(20),
          reason: 'a handful a day, with room to catch up a missed day');
    });

    test('store product ids map back to the plan', () {
      expect(SubscriptionPlan.productIds, {
        'accounts_note_premium_monthly',
        'accounts_note_premium_yearly',
      });
      final p = SubscriptionPlan.premium;
      expect(SubscriptionPlan.fromProductId(p.productId), p);
      expect(SubscriptionPlan.fromProductId(p.yearlyProductId), p);
      expect(SubscriptionPlan.periodOf(p.productId), BillingPeriod.monthly);
      expect(SubscriptionPlan.periodOf(p.yearlyProductId), BillingPeriod.yearly);
      expect(SubscriptionPlan.fromProductId('something_else'), isNull);
      expect(
        SubscriptionPlan.fromProductId('accounts_note_basic_monthly'),
        isNull,
        reason: 'Basic and Standard are no longer sold',
      );
    });

    test('a year costs ten months: two months free', () {
      double amount(String label) =>
          double.parse(label.replaceAll(RegExp(r'[^0-9.]'), ''));
      final plan = SubscriptionPlan.premium;
      expect(plan.listPrice('USD', BillingPeriod.yearly), '\$10');
      expect(plan.listPrice('INR', BillingPeriod.yearly), '₹900');
      expect(plan.listYearlySaving('USD'), '\$2');
      expect(plan.listYearlySaving('INR'), '₹180');
      for (final c in ['USD', 'INR']) {
        final monthly = amount(plan.listPrice(c));
        final yearly = amount(plan.listPrice(c, BillingPeriod.yearly));
        expect(yearly, closeTo(monthly * 10, 0.001), reason: c);
        expect(amount(plan.listYearlySaving(c)),
            closeTo(monthly * 12 - yearly, 0.001), reason: c);
      }
      expect(SubscriptionPlan.yearlyOffer, '2 months free');
    });

    test('the paid plan is higher than free', () {
      expect(
        SubscriptionPlan.premium.isHigherThan(SubscriptionPlan.free),
        isTrue,
      );
      expect(
        SubscriptionPlan.free.isHigherThan(SubscriptionPlan.premium),
        isFalse,
      );
    });

    test('an old Basic or Standard profile reads as Free in the app', () {
      expect(SubscriptionPlan.fromName('basic'), SubscriptionPlan.free);
      expect(SubscriptionPlan.fromName('standard'), SubscriptionPlan.free);
      expect(SubscriptionPlan.fromName('premium'), SubscriptionPlan.premium);
    });
  });

  group('SubscriptionStatus.effectivePlan', () {
    SubscriptionStatus status(SubscriptionState state, {int days = 10}) =>
        SubscriptionStatus(
          plan: SubscriptionPlan.premium,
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
          SubscriptionPlan.premium,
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

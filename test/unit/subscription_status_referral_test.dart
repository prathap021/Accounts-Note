import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/models/subscription_plan.dart';
import 'package:accounts_note/models/subscription_status.dart';

void main() {
  Map<String, dynamic> referralUser(Duration endsIn) => {
    'subscriptionPlan': 'premium',
    'subscriptionStatus': 'canceled',
    'subscriptionPlatform': 'referral',
    'subscriptionExpiresAt': Timestamp.fromDate(DateTime.now().add(endsIn)),
  };

  test('a referral month is Premium until it ends', () {
    final live = SubscriptionStatus.fromUserData(
      referralUser(const Duration(days: 20)),
    );
    expect(live.isReferral, isTrue);
    expect(live.effectivePlan(), SubscriptionPlan.premium);

    final over = SubscriptionStatus.fromUserData(
      referralUser(const Duration(days: -1)),
    );
    expect(over.effectivePlan(), SubscriptionPlan.free);
  });

  test('an ended referral month is not re-checked with a store', () {
    final over = SubscriptionStatus.fromUserData(
      referralUser(const Duration(days: -1)),
    );
    expect(over.needsRefresh(), isFalse);
  });

  test('a store subscription is not a referral and is still re-checked', () {
    final bought = SubscriptionStatus.fromUserData({
      'subscriptionPlan': 'premium',
      'subscriptionStatus': 'active',
      'subscriptionPlatform': 'android',
      'subscriptionExpiresAt': Timestamp.fromDate(
        DateTime.now().subtract(const Duration(days: 1)),
      ),
    });
    expect(bought.isReferral, isFalse);
    expect(bought.needsRefresh(), isTrue);
  });
}

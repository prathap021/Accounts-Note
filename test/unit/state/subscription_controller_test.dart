import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/core/constants/app_constants.dart';
import 'package:accounts_note/data/repositories/profile_repository.dart';
import 'package:accounts_note/data/repositories/subscription_repository.dart';
import 'package:accounts_note/data/repositories/transaction_repository.dart';
import 'package:accounts_note/data/subscriptions/subscription_store.dart';
import 'package:accounts_note/models/daily_usage.dart';
import 'package:accounts_note/models/subscription_plan.dart';
import 'package:accounts_note/providers/auth_provider.dart';
import 'package:accounts_note/providers/profile_provider.dart';
import 'package:accounts_note/providers/settings_provider.dart';
import 'package:accounts_note/providers/subscription_provider.dart';
import 'package:accounts_note/providers/sync_provider.dart';
import 'package:accounts_note/providers/transaction_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_subscriptions.dart';

const uid = 'user-1';

void main() {
  late FakeFirebaseFirestore firestore;
  late FakeSubscriptionStore store;
  late FakeSubscriptionBackend backend;
  late ProviderContainer container;

  setUp(() async {
    firestore = FakeFirebaseFirestore();
    await firestore.doc(FirestorePaths.user(uid)).set({'email': 'a@b.c'});
    store = FakeSubscriptionStore();
    backend = FakeSubscriptionBackend(
      firestore: firestore,
      currentUid: () => uid,
    );
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        currentUidProvider.overrideWithValue(uid),
        profileRepositoryProvider.overrideWithValue(
          ProfileRepository(firestore: firestore),
        ),
        transactionRepositoryProvider.overrideWithValue(
          TransactionRepository(firestore: firestore),
        ),
        subscriptionStoreProvider.overrideWithValue(store),
        subscriptionRepositoryProvider.overrideWithValue(backend),
      ],
    );
    addTearDown(container.dispose);
    // Keep the profile stream alive, as a screen watching it would.
    container.listen(userProfileProvider, (_, _) {});
  });

  /// Lets streams, microtasks and the fake Firestore catch up.
  Future<void> settle() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  Future<void> setUsage({int income = 0, int expense = 0}) => firestore
      .doc(FirestorePaths.usageDay(uid, todayKey()))
      .set({'income': income, 'expense': expense, 'lastTxId': 'x'});

  Future<void> setLifetime({int income = 0, int expense = 0}) => firestore
      .doc(FirestorePaths.usageLifetime(uid))
      .set({'income': income, 'expense': expense, 'lastTxId': 'x'});

  group('entry limit check', () {
    Future<EntryLimitReached?> check(TransactionType type) =>
        container.read(entryLimitCheckerProvider).check(type);

    test(
      'a free user can add 30 in total, income and expense together',
      () async {
        await setLifetime(income: 14, expense: 15);
        expect(await check(TransactionType.expense), isNull);
        await setLifetime(income: 14, expense: 16);
        final blocked = await check(TransactionType.income);
        expect(blocked, isNotNull);
        expect(blocked!.plan, SubscriptionPlan.free);
        expect(blocked.limit, 30);
        expect(blocked.isFreeAllowance, isTrue);
      },
    );

    test('all 30 may be of one type', () async {
      await setLifetime(expense: 29);
      expect(await check(TransactionType.expense), isNull);
      await setLifetime(expense: 30);
      expect(await check(TransactionType.expense), isNotNull);
    });

    test('the free entries do not come back on a new day', () async {
      // Nothing today, but 30 used on earlier days.
      await setUsage();
      await setLifetime(income: 10, expense: 20);
      expect(await check(TransactionType.expense), isNotNull);
    });

    test('entries not uploaded yet count too, whatever day', () async {
      await setLifetime(income: 14, expense: 14);
      final local = container.read(dailyUsageStoreProvider);
      await local.recordCreated(uid, todayKey(), TransactionType.income);
      await local.recordCreated(
        uid,
        todayKey(DateTime.now().subtract(const Duration(days: 1))),
        TransactionType.income,
      );
      expect(await check(TransactionType.income), isNotNull);
    });

    test('a paid plan allows 60 a day, past the free entries', () async {
      await backend.grant(uid, SubscriptionPlan.premium);
      await setLifetime(income: 500);
      await setUsage(income: 20);
      await settle();
      expect(await check(TransactionType.income), isNull);
      await setUsage(income: 30, expense: 30);
      final blocked = await check(TransactionType.income);
      expect(blocked?.plan, SubscriptionPlan.premium);
      expect(blocked?.limit, 60);
    });

    test('an expired plan is back on the free limit', () async {
      await backend.grant(
        uid,
        SubscriptionPlan.premium,
        validFor: const Duration(days: -1),
      );
      await setLifetime(expense: 30);
      await settle();
      expect(
        (await check(TransactionType.expense))?.plan,
        SubscriptionPlan.free,
      );
    });

    test("today's usage adds the server count and the device's", () async {
      container.listen(todayUsageProvider, (_, _) {});
      await setUsage(income: 2, expense: 1);
      await container
          .read(dailyUsageStoreProvider)
          .recordCreated(uid, todayKey(), TransactionType.expense);
      await settle();
      expect(
        container.read(todayUsageProvider),
        DailyUsage(day: todayKey(), income: 2, expense: 2),
      );
    });

    test('lifetime usage adds the server count and the device\'s', () async {
      container.listen(lifetimeUsageProvider, (_, _) {});
      await setLifetime(income: 7, expense: 5);
      await container
          .read(dailyUsageStoreProvider)
          .recordCreated(uid, todayKey(), TransactionType.expense);
      await settle();
      final usage = container.read(lifetimeUsageProvider);
      expect((usage.income, usage.expense), (7, 6));
    });
  });

  group('buying', () {
    Future<SubscriptionController> start() async {
      container.listen(subscriptionControllerProvider, (_, _) {});
      await settle();
      return container.read(subscriptionControllerProvider.notifier);
    }

    test('loads the store prices for the paid plan', () async {
      await start();
      final ui = container.read(subscriptionControllerProvider);
      expect(ui.storeAvailable, isTrue);
      expect(ui.priceFor(SubscriptionPlan.premium), '\$1.00');
      expect(
        ui.priceFor(SubscriptionPlan.premium, period: BillingPeriod.yearly),
        '\$10.00',
      );
    });

    test('a purchase is verified, then confirmed to the store', () async {
      final controller = await start();
      await controller.buy(SubscriptionPlan.premium);
      await settle();

      expect(store.bought, ['accounts_note_premium_monthly']);
      expect(backend.verified, hasLength(1));
      expect(
        store.completed,
        hasLength(1),
        reason: 'acknowledged only after the backend verified it',
      );
      expect(container.read(currentPlanProvider), SubscriptionPlan.premium);
      expect(container.read(subscriptionControllerProvider).purchasing, isNull);
    });

    test('the yearly toggle buys the yearly product', () async {
      final controller = await start();
      controller.selectPeriod(BillingPeriod.yearly);
      expect(
        container
            .read(subscriptionControllerProvider)
            .priceFor(SubscriptionPlan.premium),
        '\$10.00',
      );
      expect(
        container
            .read(subscriptionControllerProvider)
            .yearlySavingFor(SubscriptionPlan.premium),
        '\$2.00',
        reason: 'worked out from the store prices: 12 × \$1 − \$10',
      );
      await controller.buy(SubscriptionPlan.premium);
      await settle();

      expect(store.bought, ['accounts_note_premium_yearly']);
      expect(container.read(currentPlanProvider), SubscriptionPlan.premium);
    });

    test(
      'monthly to yearly on the same plan replaces it as an upgrade',
      () async {
        final controller = await start();
        await controller.buy(SubscriptionPlan.premium);
        await settle();
        controller.selectPeriod(BillingPeriod.yearly);
        await controller.buy(SubscriptionPlan.premium);
        await settle();

        expect(store.bought.last, 'accounts_note_premium_yearly');
        expect(store.replaced.last?.productId, 'accounts_note_premium_monthly');
        expect(store.upgrades.last, isTrue);
      },
    );

    test('yearly back to monthly is not an upgrade', () async {
      final controller = await start();
      controller.selectPeriod(BillingPeriod.yearly);
      await controller.buy(SubscriptionPlan.premium);
      await settle();
      controller.selectPeriod(BillingPeriod.monthly);
      await controller.buy(SubscriptionPlan.premium);
      await settle();

      expect(store.bought.last, 'accounts_note_premium_monthly');
      expect(store.replaced.last?.productId, 'accounts_note_premium_yearly');
      expect(store.upgrades.last, isFalse);
    });

    test('a yearly subscriber sees the yearly prices first', () async {
      await backend.grant(uid, SubscriptionPlan.premium);
      await firestore.doc(FirestorePaths.user(uid)).update({
        'subscriptionProductId': 'accounts_note_premium_yearly',
      });
      await start();
      await settle();
      expect(
        container.read(subscriptionControllerProvider).period,
        BillingPeriod.yearly,
      );
    });

    test('a cancelled purchase changes nothing', () async {
      store.nextOutcome = StorePurchaseStatus.canceled;
      final controller = await start();
      await controller.buy(SubscriptionPlan.premium);
      await settle();

      expect(backend.verified, isEmpty);
      expect(container.read(currentPlanProvider), SubscriptionPlan.free);
      expect(container.read(subscriptionControllerProvider).purchasing, isNull);
    });

    test('"already subscribed" from the store grants the owned plan', () async {
      store.own(SubscriptionPlan.premium);
      store.failWithoutProduct = true;
      final controller = await start();
      await controller.buy(SubscriptionPlan.premium);
      await settle();

      expect(backend.verified, hasLength(1));
      expect(container.read(currentPlanProvider), SubscriptionPlan.premium);
      expect(container.read(subscriptionControllerProvider).busy, isFalse);
    });

    test(
      'a failure naming no product does not leave the screen busy',
      () async {
        store.failWithoutProduct = true;
        final controller = await start();
        await controller.buy(SubscriptionPlan.premium);
        await settle();

        final ui = container.read(subscriptionControllerProvider);
        expect(ui.busy, isFalse);
        expect(ui.notice?.isError, isTrue);
        expect(container.read(currentPlanProvider), SubscriptionPlan.free);
      },
    );

    test('a pending payment waits without granting the plan', () async {
      store.nextOutcome = StorePurchaseStatus.pending;
      final controller = await start();
      await controller.buy(SubscriptionPlan.premium);
      await settle();

      expect(backend.verified, isEmpty);
      expect(
        container.read(subscriptionControllerProvider).purchasing,
        SubscriptionPlan.premium,
      );
      expect(
        container.read(subscriptionControllerProvider).notice?.message,
        contains('pending'),
      );
    });

    test(
      'a purchase the backend refuses for good is still acknowledged',
      () async {
        backend.rejectNext = const SubscriptionFailure(
          'This subscription is already used by another account.',
          code: 'already-exists',
          isFinal: true,
        );
        final controller = await start();
        await controller.buy(SubscriptionPlan.premium);
        await settle();

        expect(container.read(currentPlanProvider), SubscriptionPlan.free);
        expect(store.completed, hasLength(1));
        final notice = container.read(subscriptionControllerProvider).notice;
        expect(notice?.isError, isTrue);
        expect(notice?.message, contains('another account'));
      },
    );

    test(
      'a purchase that fails to verify for now is left for a retry',
      () async {
        backend.rejectNext = const SubscriptionFailure(
          'Could not reach the server.',
          code: 'unavailable',
        );
        final controller = await start();
        await controller.buy(SubscriptionPlan.premium);
        await settle();

        expect(
          store.completed,
          isEmpty,
          reason: 'the store re-delivers it on the next launch',
        );
      },
    );

    test('restore re-verifies what the store holds', () async {
      store.own(SubscriptionPlan.premium);
      final controller = await start();
      await controller.restore();
      await settle();

      expect(store.restoreCalls, 1);
      expect(backend.refreshCalls, 1);
      expect(container.read(currentPlanProvider), SubscriptionPlan.premium);
      expect(
        container.read(subscriptionControllerProvider).notice?.message,
        'Subscription restored.',
      );
    });

    test('a purchase left unconfirmed is picked up at launch', () async {
      store.own(SubscriptionPlan.premium, acknowledged: false);
      await start();
      await settle();

      expect(backend.verified, hasLength(1));
      expect(
        store.completed,
        hasLength(1),
        reason: 'Google Play refunds it if never acknowledged',
      );
      expect(container.read(currentPlanProvider), SubscriptionPlan.premium);
    });

    test('an already confirmed subscription is left alone at launch', () async {
      store.own(SubscriptionPlan.premium);
      await start();
      await settle();
      expect(backend.verified, isEmpty);
    });

    test('restore with nothing to restore says so', () async {
      final controller = await start();
      await controller.restore();
      await settle();

      expect(
        container.read(subscriptionControllerProvider).notice?.message,
        'No active subscription was found for this account.',
      );
    });

    test('a lapsed plan is re-checked with the backend once', () async {
      await backend.grant(
        uid,
        SubscriptionPlan.premium,
        validFor: const Duration(hours: -1),
      );
      await settle();
      await start();
      await settle();
      expect(backend.refreshCalls, 1);
    });

    test('without a store, buying explains why nothing happens', () async {
      store.available = false;
      final controller = await start();
      await controller.buy(SubscriptionPlan.premium);

      expect(store.bought, isEmpty);
      expect(
        container.read(subscriptionControllerProvider).notice?.message,
        'Purchases are not available on this device.',
      );
    });
  });
}

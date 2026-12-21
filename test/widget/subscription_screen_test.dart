import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:accounts_note/core/constants/app_constants.dart';
import 'package:accounts_note/core/theme/app_theme.dart';
import 'package:accounts_note/data/repositories/profile_repository.dart';
import 'package:accounts_note/data/repositories/transaction_repository.dart';
import 'package:accounts_note/data/subscriptions/subscription_store.dart';
import 'package:accounts_note/features/subscription/limit_reached_sheet.dart';
import 'package:accounts_note/features/subscription/subscription_screen.dart';
import 'package:accounts_note/models/subscription_plan.dart';
import 'package:accounts_note/providers/auth_provider.dart';
import 'package:accounts_note/providers/profile_provider.dart';
import 'package:accounts_note/providers/settings_provider.dart';
import 'package:accounts_note/providers/subscription_provider.dart';
import 'package:accounts_note/providers/transaction_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_subscriptions.dart';

const uid = 'user-1';

void main() {
  late FakeFirebaseFirestore firestore;
  late FakeSubscriptionStore store;
  late FakeSubscriptionBackend backend;
  late SharedPreferences prefs;

  setUp(() async {
    firestore = FakeFirebaseFirestore();
    await firestore.doc(FirestorePaths.user(uid)).set({'email': 'a@b.c'});
    store = FakeSubscriptionStore();
    backend = FakeSubscriptionBackend(
      firestore: firestore,
      currentUid: () => uid,
    );
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const SubscriptionScreen()),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          deviceCountryProvider.overrideWithValue('US'),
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
        child: MaterialApp.router(
          theme: AppTheme.light(),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder inPlan(SubscriptionPlan plan, Finder finder) => find.descendant(
    of: find.byKey(Key('plan-${plan.name}')),
    matching: finder,
  );

  testWidgets('shows the one paid plan with its price and limits', (
    tester,
  ) async {
    await pumpScreen(tester);

    final plan = SubscriptionPlan.premium;
    expect(find.byKey(const Key('plan-basic')), findsNothing);
    expect(find.byKey(const Key('plan-standard')), findsNothing);
    expect(inPlan(plan, find.text('Premium')), findsOneWidget);
    expect(inPlan(plan, find.text('\$1.00')), findsOneWidget);
    expect(inPlan(plan, find.text(' / month')), findsOneWidget);
    expect(
      inPlan(plan, find.text('1,800 transactions a month')),
      findsOneWidget,
    );
    expect(inPlan(plan, find.text('Up to 60 a day')), findsOneWidget);
    expect(
      inPlan(plan, find.text('Income or expense, in any mix')),
      findsOneWidget,
    );
    expect(inPlan(plan, find.text('Subscribe')), findsOneWidget);
    expect(find.text('Most popular'), findsNothing);
    expect(find.text('Restore purchases'), findsNothing);
  });

  testWidgets('shows the free plan and how many of its 30 entries are used', (
    tester,
  ) async {
    await firestore.doc(FirestorePaths.usageLifetime(uid)).set({
      'income': 3,
      'expense': 7,
      'lastTxId': 'x',
    });
    await pumpScreen(tester);

    expect(find.text('Free'), findsOneWidget);
    expect(find.text('No subscription'), findsOneWidget);
    expect(find.text('Free entries used'), findsOneWidget);
    expect(find.text('10 of 30'), findsOneWidget);
    expect(find.text('3 income · 7 expense'), findsOneWidget);
    expect(find.textContaining('Free: 30 entries in total'), findsOneWidget);
  });

  testWidgets('a free referral year can still be followed by buying a plan', (
    tester,
  ) async {
    await firestore.doc(FirestorePaths.user(uid)).set({
      'subscriptionPlan': 'premium',
      'subscriptionStatus': 'canceled',
      'subscriptionPlatform': 'referral',
      'subscriptionProductId': 'referral',
      'subscriptionExpiresAt': Timestamp.fromDate(
        DateTime.now().add(const Duration(days: 200)),
      ),
    }, SetOptions(merge: true));
    await pumpScreen(tester);

    expect(find.textContaining('Free from referrals'), findsOneWidget);
    expect(find.text('Current plan'), findsNothing);
    expect(
      inPlan(SubscriptionPlan.premium, find.text('Subscribe')),
      findsOneWidget,
      reason: 'a referral period is not a subscription to switch from',
    );
    expect(find.text('Manage or cancel'), findsNothing);
  });

  testWidgets('subscribing switches the screen to the new plan', (
    tester,
  ) async {
    await pumpScreen(tester);

    await tester.tap(inPlan(SubscriptionPlan.premium, find.text('Subscribe')));
    await tester.pumpAndSettle();

    expect(backend.verified, hasLength(1));
    expect(store.bought, ['accounts_note_premium_monthly']);
    expect(find.textContaining('Renews on'), findsOneWidget);
    expect(
      inPlan(SubscriptionPlan.premium, find.text('Current plan')),
      findsOneWidget,
    );
    expect(find.text('0 of 60'), findsOneWidget);
    expect(find.text("You're on Premium. Thank you!"), findsOneWidget);
    expect(find.text('Manage or cancel'), findsOneWidget);
  });

  testWidgets('the yearly toggle shows the yearly price and the saving', (
    tester,
  ) async {
    await pumpScreen(tester);
    await tester.tap(find.text('Yearly'));
    expect(find.textContaining('months free'), findsNothing);
    await tester.pumpAndSettle();

    final plan = SubscriptionPlan.premium;
    expect(inPlan(plan, find.text('\$10.00')), findsOneWidget);
    expect(inPlan(plan, find.text(' / year')), findsOneWidget);
    expect(inPlan(plan, find.text('Save \$2.00 a year')), findsOneWidget);

    await tester.tap(inPlan(plan, find.text('Subscribe')));
    await tester.pumpAndSettle();
    expect(store.bought, ['accounts_note_premium_yearly']);
    expect(inPlan(plan, find.text('Current plan')), findsOneWidget);

    // The same plan, monthly, is now a switch rather than a new purchase.
    await tester.tap(find.text('Monthly'));
    await tester.pumpAndSettle();
    expect(inPlan(plan, find.text('Switch to monthly')), findsOneWidget);
  });

  testWidgets('a cancelled plan shows when access ends', (tester) async {
    await backend.grant(
      uid,
      SubscriptionPlan.premium,
      status: 'canceled',
      autoRenewing: false,
    );
    await pumpScreen(tester);

    expect(find.textContaining('Cancelled · Premium until'), findsOneWidget);
    expect(
      inPlan(SubscriptionPlan.premium, find.text('Current plan')),
      findsOneWidget,
    );
  });

  testWidgets('says so when the device has no store', (tester) async {
    store.available = false;
    await pumpScreen(tester);

    expect(
      find.textContaining('Purchases are not available on this device'),
      findsOneWidget,
    );
    // The list price is still shown.
    expect(inPlan(SubscriptionPlan.premium, find.text('\$1')), findsOneWidget);
  });

  testWidgets('an INR user sees rupee list prices until the store answers', (
    tester,
  ) async {
    store.available = false;
    await prefs.setString('app_currency', 'INR');
    await pumpScreen(tester);

    expect(inPlan(SubscriptionPlan.premium, find.text('₹99')), findsOneWidget);
  });

  group('limit reached sheet', () {
    Future<void> pumpSheet(
      WidgetTester tester,
      EntryLimitReached reached,
    ) async {
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, _) => Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showEntryLimitReachedSheet(context, reached),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/subscription',
            builder: (_, _) => const Scaffold(body: Text('PLANS')),
          ),
        ],
      );
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('free entries used up: asks to buy Premium', (tester) async {
      await pumpSheet(
        tester,
        EntryLimitReached(
          type: TransactionType.expense,
          plan: SubscriptionPlan.free,
          limit: 30,
        ),
      );

      expect(find.text('Free entries used up'), findsOneWidget);
      expect(
        find.textContaining(
          "You've added all 30 free entries (income and expense "
          'together). Upgrade to Premium to keep adding',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('resets at midnight'), findsNothing);
      await tester.tap(find.text('See plans'));
      await tester.pumpAndSettle();
      expect(find.text('PLANS'), findsOneWidget);
    });

    testWidgets('on the top plan there is nothing to upgrade to', (
      tester,
    ) async {
      await pumpSheet(
        tester,
        EntryLimitReached(
          type: TransactionType.income,
          plan: SubscriptionPlan.premium,
          limit: 60,
        ),
      );

      expect(find.text('Daily limit reached'), findsOneWidget);
      expect(find.text('See plans'), findsNothing);
      expect(find.textContaining('You can add more tomorrow'), findsOneWidget);
    });
  });

  for (final (status, text) in [
    ('grace', 'Payment problem'),
    ('on_hold', 'On hold'),
    ('paused', 'Paused'),
    ('expired', 'ended'),
  ]) {
    testWidgets('a plan in "$status" explains itself', (tester) async {
      await backend.grant(
        uid,
        SubscriptionPlan.premium,
        status: status,
        autoRenewing: false,
      );
      await pumpScreen(tester);
      expect(find.textContaining(text), findsWidgets);
    });
  }

  testWidgets('a paid subscriber sees how to manage it', (tester) async {
    await backend.grant(uid, SubscriptionPlan.premium);
    await pumpScreen(tester);
    expect(find.textContaining('Renews on'), findsOneWidget);
    expect(find.textContaining('Manage'), findsWidgets);
  });

  testWidgets('the back arrow goes home when there is nowhere to pop', (
    tester,
  ) async {
    await pumpScreen(tester);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
  });

  testWidgets('a failed purchase is reported as an error message', (
    tester,
  ) async {
    store.nextOutcome = StorePurchaseStatus.error;
    await pumpScreen(tester);
    await tester.tap(inPlan(SubscriptionPlan.premium, find.text('Subscribe')));
    await tester.pumpAndSettle();
    expect(find.text('The purchase did not go through.'), findsOneWidget);
  });
}

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:accounts_note/core/utils/result.dart';
import 'package:accounts_note/data/repositories/feedback_repository.dart';
import 'package:accounts_note/data/repositories/referral_repository.dart';
import 'package:accounts_note/features/feedback/feedback_screen.dart';
import 'package:accounts_note/features/invite/invite_screen.dart';
import 'package:accounts_note/providers/feedback_provider.dart';
import 'package:accounts_note/providers/referral_provider.dart';

class _FakeReferrals implements ReferralRepository {
  _FakeReferrals({
    this.redeemed = false,
    this.referrals = 3,
    this.paid = 0,
    this.rewards = 0,
    this.owed = 0,
    this.redeemResult,
    this.failLoad = false,
  });

  final bool redeemed;
  final int referrals;
  final int paid;
  final int rewards;
  final int owed;
  Result<void>? redeemResult;
  bool failLoad;
  final redeemedCodes = <String>[];

  @override
  Future<Result<ReferralInfo>> myCode() async => failLoad
      ? Result.failure(const AppFailure('offline'))
      : Result.success(
          ReferralInfo(
            code: 'ABCD2345',
            rewards: rewards,
            referrals: referrals,
            paid: paid,
            perReward: 7,
            max: 3,
            days: 365,
            owed: owed,
            redeemed: redeemed,
          ),
        );

  @override
  Future<Result<void>> redeem(String code) async {
    redeemedCodes.add(code);
    return redeemResult!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  void bigScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(1800, 3600);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  group('Invite friends', () {
    Future<_FakeReferrals> pump(
      WidgetTester tester,
      _FakeReferrals fake,
    ) async {
      bigScreen(tester);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [referralRepositoryProvider.overrideWithValue(fake)],
          child: const MaterialApp(home: InviteScreen()),
        ),
      );
      await tester.pumpAndSettle();
      return fake;
    }

    testWidgets('shows the code, progress toward 7 buyers, and share', (
      tester,
    ) async {
      await pump(tester, _FakeReferrals(referrals: 12, paid: 10, rewards: 1));

      expect(find.text('ABCD 2345'), findsOneWidget);
      expect(
        find.text('3 of 7 friends subscribed toward your next free year'),
        findsOneWidget,
        reason: '10 buyers is one full set of 7, and 3 toward the next',
      );
      expect(
        find.text('12 friends have joined · 1 of 3 free years earned'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('invite-share')), findsOneWidget);
    });

    testWidgets('a year earned on a paid plan is shown as waiting', (
      tester,
    ) async {
      await pump(tester, _FakeReferrals(referrals: 8, paid: 7, owed: 1));
      expect(
        find.text(
          '8 friends have joined · 0 of 3 free years earned · 1 waiting for your plan to end',
        ),
        findsOneWidget,
      );
    });

    testWidgets('the shared message carries the code and the store link', (
      tester,
    ) async {
      final message = inviteMessage('ABCD2345', ios: false);
      expect(message, contains('ABCD2345'));
      expect(message, contains('play.google.com'));
    });

    testWidgets("entering a friend's code joins, and promises no month", (
      tester,
    ) async {
      final fake = await pump(
        tester,
        _FakeReferrals(redeemResult: Result.success(null)),
      );

      await tester.enterText(
        find.byKey(const Key('referral-code')),
        'wxyz 6789',
      );
      await tester.tap(find.byKey(const Key('referral-redeem')));
      await tester.pumpAndSettle();

      expect(fake.redeemedCodes, ['wxyz 6789']);
      expect(
        find.text('Code accepted. Thank you for joining!'),
        findsOneWidget,
      );
      expect(find.textContaining('Premium is yours'), findsNothing);
    });

    testWidgets('a refused code says why, in the field', (tester) async {
      await pump(
        tester,
        _FakeReferrals(
          redeemResult: Result.failure(
            const AppFailure(
              'That is your own code. Share it with a friend instead.',
            ),
          ),
        ),
      );

      await tester.enterText(
        find.byKey(const Key('referral-code')),
        'ABCD2345',
      );
      await tester.tap(find.byKey(const Key('referral-redeem')));
      await tester.pumpAndSettle();

      expect(find.textContaining('your own code'), findsOneWidget);
    });

    testWidgets('an empty field asks for a code without calling the server', (
      tester,
    ) async {
      final fake = await pump(tester, _FakeReferrals());
      await tester.tap(find.byKey(const Key('referral-redeem')));
      await tester.pumpAndSettle();

      expect(find.text('Enter the code first'), findsOneWidget);
      expect(fake.redeemedCodes, isEmpty);
    });

    testWidgets('someone who already used a code is not asked again', (
      tester,
    ) async {
      await pump(tester, _FakeReferrals(redeemed: true));
      expect(find.byKey(const Key('referral-code')), findsNothing);
      expect(find.textContaining('already joined with a code'), findsOneWidget);
    });
  });

  group('Send feedback', () {
    late List<({FeedbackType type, String message, bool email})> sent;
    Result<bool> outcome = Result.success(true);

    Future<void> pump(WidgetTester tester) async {
      bigScreen(tester);
      sent = [];
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, _) => Scaffold(
              body: TextButton(
                onPressed: () => context.push('/feedback'),
                child: const Text('open'),
              ),
            ),
          ),
          GoRoute(path: '/feedback', builder: (_, _) => const FeedbackScreen()),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            feedbackSenderProvider.overrideWithValue(({
              required FeedbackType type,
              required String message,
              required bool includeEmail,
            }) async {
              sent.add((type: type, message: message, email: includeEmail));
              return outcome;
            }),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('sends the type, message and email choice, then closes', (
      tester,
    ) async {
      outcome = Result.success(true);
      await pump(tester);

      await tester.tap(find.byKey(const Key('feedback-type-idea')));
      await tester.enterText(
        find.byKey(const Key('feedback-message')),
        'Please add a widget',
      );
      await tester.tap(find.byKey(const Key('feedback-email')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('feedback-send')));
      await tester.pumpAndSettle();

      expect(sent, hasLength(1));
      expect(sent.single.type, FeedbackType.idea);
      expect(sent.single.message, 'Please add a widget');
      expect(sent.single.email, isFalse);
      expect(
        find.text('Send feedback'),
        findsNothing,
        reason: 'the screen closed',
      );
      expect(find.textContaining('Thank you'), findsOneWidget);
    });

    testWidgets('a failure stays on screen so the text is not lost', (
      tester,
    ) async {
      outcome = Result.failure(
        const AppFailure('Tell us a little more, at least a few words.'),
      );
      await pump(tester);

      await tester.enterText(find.byKey(const Key('feedback-message')), 'hi');
      await tester.tap(find.byKey(const Key('feedback-send')));
      await tester.pumpAndSettle();

      expect(find.textContaining('a little more'), findsOneWidget);
      expect(find.text('hi'), findsOneWidget);
    });

    testWidgets('queued feedback says it will be sent later', (tester) async {
      outcome = Result.success(false);
      await pump(tester);

      await tester.enterText(
        find.byKey(const Key('feedback-message')),
        'It crashed offline',
      );
      await tester.tap(find.byKey(const Key('feedback-send')));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('sent when you are back online'),
        findsOneWidget,
      );
    });
  });

  group('Invite extras', () {
    Future<void> pump(WidgetTester tester, _FakeReferrals fake) async {
      bigScreen(tester);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [referralRepositoryProvider.overrideWithValue(fake)],
          child: const MaterialApp(home: InviteScreen()),
        ),
      );
      await tester.pumpAndSettle();
    }

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const share = MethodChannel('dev.fluttercommunity.plus/share');
    tearDown(() => messenger.setMockMethodCallHandler(share, null));

    testWidgets('copying the code confirms it', (tester) async {
      String? copied;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await pump(tester, _FakeReferrals());
      await tester.tap(find.byKey(const Key('copy-referral-code')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Code copied'), findsOneWidget);
      expect(copied, 'ABCD2345');
    });

    testWidgets('sharing opens the share sheet', (tester) async {
      var shared = 0;
      messenger.setMockMethodCallHandler(share, (call) async {
        shared++;
        return 'dev.fluttercommunity.plus/share/success';
      });
      await pump(tester, _FakeReferrals());
      await tester.tap(find.byKey(const Key('invite-share')));
      await tester.pumpAndSettle();
      expect(shared, 1);
    });

    testWidgets('a share sheet that fails is reported', (tester) async {
      messenger.setMockMethodCallHandler(
        share,
        (call) async => throw PlatformException(code: 'x'),
      );
      await pump(tester, _FakeReferrals());
      await tester.tap(find.byKey(const Key('invite-share')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(SnackBar), findsOneWidget);
    });

    testWidgets('a code that cannot load offers a retry', (tester) async {
      final fake = _FakeReferrals(failLoad: true);
      await pump(tester, fake);
      expect(find.textContaining('Could not load your code'), findsOneWidget);
      fake.failLoad = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('ABCD 2345'), findsOneWidget);
    });
  });
}

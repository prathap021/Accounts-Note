import 'package:flutter/material.dart';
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
  _FakeReferrals({this.redeemed = false, this.redeemResult});

  final bool redeemed;
  Result<ReferralReward>? redeemResult;
  final redeemedCodes = <String>[];

  @override
  Future<Result<ReferralInfo>> myCode() async => Result.success(
    ReferralInfo(
      code: 'ABCD2345',
      rewards: 2,
      referrals: 3,
      max: 12,
      days: 30,
      redeemed: redeemed,
    ),
  );

  @override
  Future<Result<ReferralReward>> redeem(String code) async {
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

    testWidgets('shows the code, the progress and the share button', (
      tester,
    ) async {
      await pump(tester, _FakeReferrals());

      expect(find.text('ABCD 2345'), findsOneWidget);
      expect(find.text('2 of 12 free months earned · 3 friends joined'),
          findsOneWidget);
      expect(find.byKey(const Key('invite-share')), findsOneWidget);
    });

    testWidgets('the shared message carries the code and the store link', (
      tester,
    ) async {
      final message = inviteMessage('ABCD2345', ios: false);
      expect(message, contains('ABCD2345'));
      expect(message, contains('play.google.com'));
      expect(message, contains('a month of Premium'));
    });

    testWidgets('entering a friend\'s code grants the month', (tester) async {
      final fake = await pump(
        tester,
        _FakeReferrals(
          redeemResult: Result.success(
            ReferralReward(
              days: 30,
              friendRewarded: true,
              expiresAt: DateTime.utc(2027, 1, 15),
            ),
          ),
        ),
      );

      await tester.enterText(find.byKey(const Key('referral-code')), 'wxyz 6789');
      await tester.tap(find.byKey(const Key('referral-redeem')));
      await tester.pumpAndSettle();

      expect(fake.redeemedCodes, ['wxyz 6789']);
      expect(find.textContaining('Premium is yours until'), findsOneWidget);
    });

    testWidgets('a refused code says why, in the field', (tester) async {
      await pump(
        tester,
        _FakeReferrals(
          redeemResult: Result.failure(
            const AppFailure('That is your own code. Share it with a friend instead.'),
          ),
        ),
      );

      await tester.enterText(find.byKey(const Key('referral-code')), 'ABCD2345');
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

      expect(find.text("Enter your friend's code"), findsOneWidget);
      expect(fake.redeemedCodes, isEmpty);
    });

    testWidgets('someone who already used a code is not asked again', (
      tester,
    ) async {
      await pump(tester, _FakeReferrals(redeemed: true));
      expect(find.byKey(const Key('referral-code')), findsNothing);
      expect(find.textContaining('already used a referral code'), findsOneWidget);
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
      expect(find.text('Send feedback'), findsNothing, reason: 'the screen closed');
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

      expect(find.textContaining('sent when you are back online'), findsOneWidget);
    });
  });
}

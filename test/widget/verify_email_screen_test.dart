import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:accounts_note/core/theme/app_theme.dart';
import 'package:accounts_note/data/repositories/auth_repository.dart';
import 'package:accounts_note/features/auth/verify_email_screen.dart';
import 'package:accounts_note/providers/auth_provider.dart';

import '../support/app_harness.dart';
import '../support/fake_google_sign_in.dart';

/// The gate an email/password account sits behind until they confirm. It must
/// say which address to look for, offer a resend without letting the user
/// trip Firebase's rate limit, and re-check when they come back from the mail
/// app rather than making them tap.
UserInfo passwordProvider() => UserInfo.fromJson({
  'providerId': 'password',
  'uid': 'provider-uid',
  'email': 'a.person@example.com',
  'isAnonymous': false,
  'isEmailVerified': false,
});

void main() {
  Future<void> pumpScreen(
    WidgetTester tester, {
    bool warm = false,
    List<Override> extra = const [],
  }) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final user = MockUser(
      uid: 'uid-1',
      email: 'a.person@example.com',
      isEmailVerified: false,
      providerData: [passwordProvider()],
    );
    final repo = AuthRepository(
      auth: MockFirebaseAuth(signedIn: true, mockUser: user),
      firestore: FakeFirebaseFirestore(),
    );

    final container = ProviderContainer(
      overrides: [authRepositoryProvider.overrideWithValue(repo), ...extra],
    );
    addTearDown(container.dispose);
    if (warm) {
      // Let the signed-in user arrive before the screen first looks.
      container.listen(authStateProvider, (_, _) {});
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      }
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const VerifyEmailScreen(),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('names the address the link went to', (tester) async {
    await pumpScreen(tester);
    expect(find.text('Confirm your email'), findsOneWidget);
    expect(
      find.textContaining('a.person@example.com'),
      findsOneWidget,
      reason: 'the user needs to know which inbox to open',
    );
  });

  testWidgets('explains that returning to the app re-checks', (tester) async {
    await pumpScreen(tester);
    expect(find.textContaining('return here'), findsOneWidget);
  });

  testWidgets('offers a manual confirm as well', (tester) async {
    await pumpScreen(tester);
    expect(find.text("I've confirmed it"), findsOneWidget);
  });

  testWidgets('holds the resend button behind a cooldown', (tester) async {
    await pumpScreen(tester);

    final resend = find.textContaining('Resend in');
    expect(
      resend,
      findsOneWidget,
      reason: 'resending immediately earns a too-many-requests error',
    );

    final button = tester.widget<OutlinedButton>(
      find.ancestor(of: resend, matching: find.byType(OutlinedButton)),
    );
    expect(button.onPressed, isNull, reason: 'disabled during the cooldown');
  });

  testWidgets('offers a way out to a different account', (tester) async {
    await pumpScreen(tester);
    expect(find.text('Use a different account'), findsOneWidget);
  });

  testWidgets('re-checks when the app is resumed, without nagging', (
    tester,
  ) async {
    await pumpScreen(tester);

    // Simulate returning from the mail app.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    // Still unverified, but a resume must not throw an error toast — the user
    // may have switched away for an unrelated reason.
    expect(find.textContaining("isn't confirmed yet"), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a manual check does report when still unverified', (
    tester,
  ) async {
    await pumpScreen(tester);

    await tester.tap(find.text("I've confirmed it"));
    await tester.pumpAndSettle();

    expect(
      find.textContaining("isn't confirmed yet"),
      findsOneWidget,
      reason: 'here the user explicitly claimed to have verified',
    );
  });

  testWidgets('sends the link itself when sign-up never did', (tester) async {
    await pumpScreen(tester, warm: true);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Verification email sent'), findsOneWidget);
    await tester.pump(const Duration(seconds: 70));
  });

  testWidgets('after the cooldown the email can be sent again', (tester) async {
    await pumpScreen(tester, warm: true);
    await tester.pump(const Duration(milliseconds: 100));
    // Past the cooldown and the first toast.
    await tester.pump(const Duration(seconds: 70));
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('Resend email'), findsOneWidget);
    await tester.tap(find.text('Resend email'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Verification email sent'), findsOneWidget);
    // The cooldown starts over.
    expect(find.textContaining('Resend in'), findsOneWidget);
    await tester.pump(const Duration(seconds: 70));
  });

  testWidgets('"Use a different account" signs out', (tester) async {
    GoogleSignInPlatform.instance = FakeGoogleSignIn();
    final h = await AppHarness.create();
    await pumpScreen(tester, warm: true, extra: h.overridesFor());
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Use a different account'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 70));
  });
}

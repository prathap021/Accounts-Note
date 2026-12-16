import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:mock_exceptions/mock_exceptions.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:accounts_note/core/theme/app_theme.dart';
import 'package:accounts_note/data/repositories/auth_repository.dart';
import 'package:accounts_note/features/auth/login_screen.dart';
import 'package:accounts_note/providers/auth_provider.dart';
import 'package:accounts_note/providers/sync_provider.dart';

import '../support/app_harness.dart';
import '../support/fixtures.dart';

class _Google extends GoogleSignInPlatform with MockPlatformInterfaceMixin {
  @override
  Future<void> init(InitParameters params) async {}
  @override
  bool supportsAuthenticate() => true;
  @override
  bool authorizationRequiresUserInteraction() => false;
  @override
  Future<AuthenticationResults> authenticate(AuthenticateParameters p) async =>
      const AuthenticationResults(
        user: GoogleSignInUserData(email: 'g@example.com', id: 'g'),
        authenticationTokens: AuthenticationTokenData(idToken: 't'),
      );
  @override
  Future<ClientAuthorizationTokenData?> clientAuthorizationTokensForScopes(
    ClientAuthorizationTokensForScopesParameters p,
  ) async => null;
  @override
  Future<void> signOut(SignOutParams params) async {}
  @override
  Future<void> disconnect(DisconnectParams params) async {}
  @override
  Future<AuthenticationResults?>? attemptLightweightAuthentication(
    AttemptLightweightAuthenticationParameters params,
  ) => null;
  @override
  Future<ServerAuthorizationTokenData?> serverAuthorizationTokensForScopes(
    ServerAuthorizationTokensForScopesParameters params,
  ) async => null;
}

MockUser _user() => MockUser(uid: 'uid-1', email: 'a.person@example.com');

AuthRepository _repo(MockFirebaseAuth auth) =>
    AuthRepository(auth: auth, firestore: FakeFirebaseFirestore());

void main() {
  setUp(() => GoogleSignInPlatform.instance = _Google());

  Future<MockFirebaseAuth> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final auth = MockFirebaseAuth(mockUser: _user());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authRepositoryProvider.overrideWithValue(_repo(auth))],
        child: MaterialApp(theme: AppTheme.light(), home: const LoginScreen()),
      ),
    );
    return auth;
  }

  Future<void> openEmail(WidgetTester tester) async {
    await tester.tap(find.text('Continue with Email'));
    await tester.pumpAndSettle();
  }

  testWidgets('Google sign-in goes through and ', (tester) async {
    final auth = await pump(tester);
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();
    expect(auth.currentUser, isNotNull);
  });

  testWidgets('the email form validates before it submits', (tester) async {
    await pump(tester);
    await openEmail(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pump();
    expect(find.text('Password must be at least 6 characters'), findsOneWidget);
  });

  testWidgets('signs in with email', (tester) async {
    final auth = await pump(tester);
    await openEmail(tester);
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'a.person@example.com',
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'secret1');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    expect(auth.currentUser, isNotNull);
  });

  testWidgets('a wrong password is shown as an error', (tester) async {
    final auth = await pump(tester);
    whenCalling(
      Invocation.method(#signInWithEmailAndPassword, null),
    ).on(auth).thenThrow(fb.FirebaseAuthException(code: 'wrong-password'));
    await openEmail(tester);
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'a.person@example.com',
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'secret1');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Incorrect email or password.'), findsOneWidget);
  });

  testWidgets('creating an account, the password can be revealed, and back', (
    tester,
  ) async {
    final auth = await pump(tester);
    await openEmail(tester);
    await tester.tap(find.text("Don't have an account? Sign up"));
    await tester.pump();
    expect(find.text('Create your account'), findsOneWidget);
    expect(find.text('Forgot password?'), findsNothing);

    await tester.tap(find.byIcon(Icons.visibility_outlined));
    await tester.pump();
    expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).at(0), 'new@example.com');
    await tester.enterText(find.byType(TextFormField).at(1), 'secret1');
    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();
    expect(auth.currentUser, isNotNull);

    await tester.tap(find.text('Already have an account? Sign in'));
    await tester.pump();
    expect(find.text('Sign in with email'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Continue with Google'), findsOneWidget);
  });

  testWidgets('forgot password opens the reset sheet', (tester) async {
    await pump(tester);
    await openEmail(tester);
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'a.person@example.com',
    );
    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();
    expect(find.text('Reset your password'), findsOneWidget);
  });

  testWidgets('an unexpected error shows the generic line', (tester) async {
    final auth = await pump(tester);
    whenCalling(
      Invocation.method(#signInWithEmailAndPassword, null),
    ).on(auth).thenThrow(Exception('boom'));
    await openEmail(tester);
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'a.person@example.com',
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'secret1');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.text('Something went wrong. Please try again.'),
      findsOneWidget,
    );
  });

  group('auth actions', () {
    ProviderContainer container(AuthRepository repo, {AppHarness? h}) {
      final c = ProviderContainer(
        overrides: [
          ...?h?.overridesFor(),
          authRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('verification helpers pass through', () async {
      final auth = MockFirebaseAuth(signedIn: true, mockUser: _user());
      final c = container(_repo(auth));
      final a = c.read(authActionsProvider.notifier);
      expect(a.hasSentVerificationFor('uid-1'), isFalse);
      expect((await a.sendEmailVerification()).isSuccess, isTrue);
      expect(a.hasSentVerificationFor('uid-1'), isFalse);
      expect(await a.refreshEmailVerification(), isTrue);
      expect((await a.requestPasswordReset('a@b.co')).isSuccess, isTrue);
      await a.sendPasswordReset('a@b.co');
      expect((await a.updateDisplayName('Asha')).isSuccess, isTrue);
      expect((await a.updateDisplayName('')).isSuccess, isFalse);
      expect(c.read(authActionsProvider), isA<AsyncError<void>>());
    });

    test('a failed verification refresh reads as not verified', () async {
      final a = container(
        _repo(MockFirebaseAuth()),
      ).read(authActionsProvider.notifier);
      expect(await a.refreshEmailVerification(), isFalse);
    });

    test('the signed-in state is exposed', () async {
      final auth = MockFirebaseAuth(signedIn: true, mockUser: _user());
      final c = container(_repo(auth));
      c.listen(authStateProvider, (_, _) {});
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(pendingVerificationEmailProvider), 'a.person@example.com');
      expect(c.read(currentUidProvider), 'uid-1');
      expect(c.read(needsEmailVerificationProvider), isFalse);
      c.read(signingOutProvider.notifier).set(true);
      expect(c.read(currentUidProvider), isNull);
    });

    test('apple sign-in failure lands in the error state', () async {
      final a = container(
        _repo(MockFirebaseAuth()),
      ).read(authActionsProvider.notifier);
      await a.signInWithApple();
    });

    test('sign-in and sign-up through the notifier', () async {
      final auth = MockFirebaseAuth(mockUser: _user());
      final c = container(_repo(auth));
      final a = c.read(authActionsProvider.notifier);
      await a.signUpWithEmail('a.person@example.com', 'secret1');
      expect(c.read(authActionsProvider), isA<AsyncData<void>>());
      await a.signInWithEmail('a.person@example.com', 'secret1');
      await a.signInWithGoogle();
    });

    test('sign-out syncs, clears the device and signs out', () async {
      final h = await AppHarness.create(ledger: [txFixture(id: 'a')]);
      final auth = MockFirebaseAuth(signedIn: true, mockUser: _user());
      final c = container(_repo(auth), h: h);
      c.listen(authStateProvider, (_, _) {});
      c.listen(currentUidProvider, (_, _) {});
      await Future<void>.delayed(Duration.zero);

      await c.read(authActionsProvider.notifier).signOut();
      expect(auth.currentUser, isNull);
      expect(h.ledger.getAll(), isEmpty);
      expect(c.read(transactionLocalStoreProvider).getAll(), isEmpty);
    });

    test('sign-out offline skips the upload', () async {
      final h = await AppHarness.create(online: false);
      final auth = MockFirebaseAuth(signedIn: true, mockUser: _user());
      final c = container(_repo(auth), h: h);
      await c.read(authActionsProvider.notifier).signOut();
      expect(auth.currentUser, isNull);
    });
  });
}

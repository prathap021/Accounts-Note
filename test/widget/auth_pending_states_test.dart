import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/core/theme/app_theme.dart';
import 'package:accounts_note/core/utils/result.dart';
import 'package:accounts_note/data/repositories/auth_repository.dart';
import 'package:accounts_note/features/auth/login_screen.dart';
import 'package:accounts_note/features/auth/verify_email_screen.dart';
import 'package:accounts_note/providers/auth_provider.dart';

/// An auth repository whose calls wait on the test, so the in-flight
/// (spinner) and failure states can be looked at.
class _Repo extends AuthRepository {
  _Repo(MockFirebaseAuth auth)
    : super(auth: auth, firestore: FakeFirebaseFirestore());

  final signIn = Completer<Result<fb.User>>();
  final refresh = Completer<Result<bool>>();
  bool failSend = false;

  @override
  Future<Result<fb.User>> signInWithGoogle() => signIn.future;

  @override
  Future<Result<fb.User>> signInWithEmail(String e, String p) => signIn.future;

  @override
  Future<Result<bool>> refreshEmailVerification() => refresh.future;

  @override
  Future<Result<void>> sendEmailVerification() async => failSend
      ? Result.failure(const AppFailure('Could not send it.'))
      : Result.success(null);
}

void main() {
  Future<_Repo> pump(
    WidgetTester tester,
    Widget home, {
    bool warm = false,
  }) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _Repo(
      MockFirebaseAuth(
        signedIn: true,
        mockUser: MockUser(uid: 'u', email: 'a.person@example.com'),
      ),
    );
    final c = ProviderContainer(
      overrides: [authRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(c.dispose);
    if (warm) {
      c.listen(authStateProvider, (_, _) {});
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      }
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(theme: AppTheme.light(), home: home),
      ),
    );
    await tester.pump();
    return repo;
  }

  testWidgets('Google button shows a spinner while signing in', (tester) async {
    await pump(tester, const LoginScreen());
    await tester.tap(find.text('Continue with Google'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('the email submit shows a spinner while signing in', (
    tester,
  ) async {
    await pump(tester, const LoginScreen());
    await tester.tap(find.text('Continue with Email'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'a@example.com');
    await tester.enterText(find.byType(TextFormField).at(1), 'secret1');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('confirm button shows a spinner while checking', (tester) async {
    await pump(tester, const VerifyEmailScreen());
    await tester.tap(find.text("I've confirmed it"));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('a failed first send is reported', (tester) async {
    tester.view.physicalSize = const Size(900, 1400);
    final repo = await pump(tester, const SizedBox(), warm: true);
    repo.failSend = true;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: ProviderScope.containerOf(
          tester.element(find.byType(SizedBox).first),
        ),
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: VerifyEmailScreen()),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Could not send it.'), findsOneWidget);
  });

  testWidgets('a failed resend is reported and not counted down', (
    tester,
  ) async {
    final repo = await pump(
      tester,
      const Scaffold(body: VerifyEmailScreen()),
      warm: true,
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 70));
    await tester.pump(const Duration(seconds: 5));
    repo.failSend = true;
    await tester.tap(find.text('Resend email'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Could not send it.'), findsWidgets);
    await tester.pump(const Duration(seconds: 70));
  });
}

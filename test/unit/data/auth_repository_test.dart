import 'dart:io';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:mock_exceptions/mock_exceptions.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sign_in_with_apple_platform_interface/sign_in_with_apple_platform_interface.dart';
import 'package:accounts_note/core/constants/app_constants.dart';
import 'package:accounts_note/data/repositories/auth_repository.dart';

/// The Google sign-in plugin, answering from the test.
class _FakeGoogle extends GoogleSignInPlatform with MockPlatformInterfaceMixin {
  GoogleSignInExceptionCode? failWith;
  String? idToken = 'id-token';
  bool signOutFails = false;

  @override
  Future<void> init(InitParameters params) async {}

  @override
  bool supportsAuthenticate() => true;

  @override
  bool authorizationRequiresUserInteraction() => false;

  @override
  Future<AuthenticationResults> authenticate(
    AuthenticateParameters params,
  ) async {
    if (failWith != null) {
      throw GoogleSignInException(code: failWith!, description: 'test');
    }
    return AuthenticationResults(
      user: const GoogleSignInUserData(
        email: 'g@example.com',
        id: 'g-1',
        displayName: 'Gee',
      ),
      authenticationTokens: AuthenticationTokenData(idToken: idToken),
    );
  }

  @override
  Future<ClientAuthorizationTokenData?> clientAuthorizationTokensForScopes(
    ClientAuthorizationTokensForScopesParameters params,
  ) async => const ClientAuthorizationTokenData(accessToken: 'access');

  @override
  Future<void> signOut(SignOutParams params) async {
    if (signOutFails) throw StateError('already signed out');
  }

  @override
  Future<AuthenticationResults?>? attemptLightweightAuthentication(
    AttemptLightweightAuthenticationParameters params,
  ) => null;

  @override
  Future<void> disconnect(DisconnectParams params) async {}

  @override
  Future<ServerAuthorizationTokenData?> serverAuthorizationTokensForScopes(
    ServerAuthorizationTokensForScopesParameters params,
  ) async => null;
}

class _FakeApple extends SignInWithApplePlatform
    with MockPlatformInterfaceMixin {
  Object? failWith;
  String? given = 'Ana';
  String? family = 'Lee';

  @override
  Future<AuthorizationCredentialAppleID> getAppleIDCredential({
    required List<AppleIDAuthorizationScopes> scopes,
    WebAuthenticationOptions? webAuthenticationOptions,
    String? nonce,
    String? state,
  }) async {
    if (failWith != null) throw failWith!;
    return AuthorizationCredentialAppleID(
      userIdentifier: 'a-1',
      givenName: given,
      familyName: family,
      authorizationCode: 'code',
      email: 'a@example.com',
      identityToken: 'apple-token',
      state: state,
    );
  }
}

UserInfo _password() => UserInfo.fromJson({
  'providerId': 'password',
  'uid': 'p',
  'email': 'a.person@example.com',
  'isAnonymous': false,
  'isEmailVerified': false,
});

void main() {
  late FakeFirebaseFirestore firestore;
  late MockFirebaseAuth auth;
  late AuthRepository repo;
  late _FakeGoogle google;
  late _FakeApple apple;

  MockUser user({bool verified = false, String? name}) => MockUser(
    uid: 'uid-1',
    email: 'a.person@example.com',
    displayName: name,
    isEmailVerified: verified,
    providerData: [_password()],
  );

  void build({MockUser? signedIn}) {
    firestore = FakeFirebaseFirestore();
    auth = MockFirebaseAuth(signedIn: signedIn != null, mockUser: signedIn ?? user());
    repo = AuthRepository(auth: auth, firestore: firestore);
  }

  setUp(() {
    google = _FakeGoogle();
    apple = _FakeApple();
    GoogleSignInPlatform.instance = google;
    SignInWithApplePlatform.instance = apple;
    build();
  });

  group('email sign-in', () {
    test('signs in and creates the profile once, with default categories',
        () async {
      final first = await repo.signInWithEmail('  A.Person@Example.com ', 'pw');
      expect(first.isSuccess, isTrue);
      final doc = await firestore.collection('users').doc('uid-1').get();
      expect(doc.exists, isTrue);
      final seeded = await firestore
          .collection(FirestorePaths.categories('uid-1'))
          .get();
      expect(seeded.docs, isNotEmpty);

      final count = seeded.docs.length;
      await repo.signInWithEmail('a.person@example.com', 'pw');
      final again = await firestore
          .collection(FirestorePaths.categories('uid-1'))
          .get();
      expect(again.docs.length, count, reason: 'seeded only for a new profile');
    });

    for (final (code, text) in [
      ('user-not-found', 'No account found with this email.'),
      ('wrong-password', 'Incorrect email or password.'),
      ('invalid-credential', 'Incorrect email or password.'),
      ('email-already-in-use', 'An account already exists with this email.'),
      ('weak-password', 'Please choose a stronger password (min. 6 characters).'),
      ('invalid-email', 'Please enter a valid email address.'),
      ('requires-recent-login', 'Please sign in again to continue.'),
      ('missing-id-token', 'Google confirmation failed. Check SHA fingerprints in Firebase and try again.'),
      ('too-many-requests', 'Too many attempts. Please wait a minute and try again.'),
      ('network-request-failed', 'Network error. Check your connection and try again.'),
      ('canceled', 'Sign-in was canceled.'),
      ('something-new', 'Authentication failed. Please try again.'),
    ]) {
      test('maps "$code" to a plain message', () async {
        whenCalling(Invocation.method(#signInWithEmailAndPassword, null))
            .on(auth)
            .thenThrow(FirebaseAuthException(code: code));
        final r = await repo.signInWithEmail('a@b.co', 'pw');
        expect(r.isSuccess, isFalse);
        r.when(
          success: (_) => fail('should fail'),
          failure: (f) {
            expect(f.userMessage, text);
            expect(f.code, code);
          },
        );
      });
    }

    test('an unexpected error becomes a generic message', () async {
      whenCalling(Invocation.method(#signInWithEmailAndPassword, null))
          .on(auth)
          .thenThrow(Exception('boom'));
      final r = await repo.signInWithEmail('a@b.co', 'pw');
      r.when(
        success: (_) => fail('should fail'),
        failure: (f) => expect(f.userMessage, contains('Something went wrong')),
      );
    });
  });

  group('sign up', () {
    test('sends the verification link and remembers it', () async {
      final r = await repo.signUpWithEmail('New@Example.com', 'secret1');
      expect(r.isSuccess, isTrue);
      final uid = r.when(success: (u) => u.uid, failure: (_) => '');
      expect(repo.hasSentVerificationFor(uid), isTrue);
      expect(repo.hasSentVerificationFor('other'), isFalse);
    });

    test('still succeeds when the link cannot be sent', () async {
      final u = user();
      firestore = FakeFirebaseFirestore();
      auth = MockFirebaseAuth(mockUser: u);
      repo = AuthRepository(auth: auth, firestore: firestore);
      whenCalling(Invocation.method(#sendEmailVerification, null))
          .on(u)
          .thenThrow(FirebaseAuthException(code: 'too-many-requests'));
      final r = await repo.signUpWithEmail('a@b.co', 'secret1');
      expect(r.isSuccess, isTrue);
      expect(repo.hasSentVerificationFor('uid-1'), isFalse);
    });

    test('reports an email already in use', () async {
      whenCalling(Invocation.method(#createUserWithEmailAndPassword, null))
          .on(auth)
          .thenThrow(FirebaseAuthException(code: 'email-already-in-use'));
      final r = await repo.signUpWithEmail('a@b.co', 'secret1');
      r.when(
        success: (_) => fail('should fail'),
        failure: (f) => expect(f.code, 'email-already-in-use'),
      );
    });

    test('an unexpected error is generic', () async {
      whenCalling(Invocation.method(#createUserWithEmailAndPassword, null))
          .on(auth)
          .thenThrow(Exception('x'));
      expect((await repo.signUpWithEmail('a@b.co', 'secret1')).isSuccess,
          isFalse);
    });
  });

  group('email verification', () {
    test('needs a signed-in user', () async {
      expect((await repo.sendEmailVerification()).isSuccess, isFalse);
      expect((await repo.refreshEmailVerification()).isSuccess, isFalse);
    });

    test('does nothing for an already verified address', () async {
      build(signedIn: user(verified: true));
      expect((await repo.sendEmailVerification()).isSuccess, isTrue);
      final r = await repo.refreshEmailVerification();
      expect(r.when(success: (v) => v, failure: (_) => false), isTrue);
    });

    test('sends the link and remembers it', () async {
      build(signedIn: user());
      expect((await repo.sendEmailVerification()).isSuccess, isTrue);
      expect(repo.hasSentVerificationFor('uid-1'), isTrue);
      final r = await repo.refreshEmailVerification();
      expect(r.when(success: (v) => v, failure: (_) => true), isFalse);
    });

    test('a rate limit is reported, not thrown', () async {
      build(signedIn: user());
      whenCalling(Invocation.method(#sendEmailVerification, null))
          .on(auth.currentUser! as MockUser)
          .thenThrow(FirebaseAuthException(code: 'too-many-requests'));
      final r = await repo.sendEmailVerification();
      r.when(
        success: (_) => fail('should fail'),
        failure: (f) => expect(f.code, 'too-many-requests'),
      );
    });

    test('an unexpected send error is generic', () async {
      build(signedIn: user());
      whenCalling(Invocation.method(#sendEmailVerification, null))
          .on(auth.currentUser! as MockUser)
          .thenThrow(Exception('x'));
      expect((await repo.sendEmailVerification()).isSuccess, isFalse);
    });

    test('a failed reload is reported', () async {
      build(signedIn: user());
      whenCalling(Invocation.method(#reload, null))
          .on(auth.currentUser! as MockUser)
          .thenThrow(FirebaseAuthException(code: 'network-request-failed'));
      expect((await repo.refreshEmailVerification()).isSuccess, isFalse);

      build(signedIn: user());
      whenCalling(Invocation.method(#reload, null))
          .on(auth.currentUser! as MockUser)
          .thenThrow(Exception('x'));
      expect((await repo.refreshEmailVerification()).isSuccess, isFalse);
    });
  });

  group('password reset', () {
    test('sends the email', () async {
      expect((await repo.sendPasswordReset(' A@B.co ')).isSuccess, isTrue);
    });

    for (final (code, text) in [
      ('user-not-found', 'Please enter a registered email address.'),
      ('invalid-email', 'Please enter a valid email address.'),
      ('missing-email', 'Please enter your email address.'),
      ('too-many-requests', 'Too many attempts. Please wait a minute and try again.'),
      ('network-request-failed', 'Network error. Check your connection and try again.'),
      ('other', 'Could not send the reset link. Please try again.'),
    ]) {
      test('wording for $code', () {
        expect(AuthRepository.passwordResetErrorMessage(code), text);
      });
    }

    test('a Firebase error carries the wording', () async {
      whenCalling(Invocation.method(#sendPasswordResetEmail, null))
          .on(auth)
          .thenThrow(FirebaseAuthException(code: 'invalid-email'));
      final r = await repo.sendPasswordReset('x');
      r.when(
        success: (_) => fail('should fail'),
        failure: (f) =>
            expect(f.userMessage, 'Please enter a valid email address.'),
      );
    });

    test('an unexpected error is generic', () async {
      whenCalling(Invocation.method(#sendPasswordResetEmail, null))
          .on(auth)
          .thenThrow(Exception('x'));
      expect((await repo.sendPasswordReset('x')).isSuccess, isFalse);
    });
  });

  group('profile', () {
    test('needs a signed-in user', () async {
      expect((await repo.updateDisplayName('Asha')).isSuccess, isFalse);
      expect(
          (await repo.updateProfilePhoto(File('none.jpg'))).isSuccess, isFalse);
    });

    test('validates the name', () async {
      build(signedIn: user());
      final empty = await repo.updateDisplayName('   ');
      empty.when(
          success: (_) => fail('x'), failure: (f) => expect(f.code, 'empty-name'));
      final long = await repo.updateDisplayName('x' * 61);
      long.when(
          success: (_) => fail('x'),
          failure: (f) => expect(f.code, 'name-too-long'));
    });

    test('saves a trimmed name to Auth and the profile', () async {
      build(signedIn: user());
      expect((await repo.updateDisplayName('  Asha Rao ')).isSuccess, isTrue);
      final doc = await firestore.collection('users').doc('uid-1').get();
      expect(doc.data()!['displayName'], 'Asha Rao');
    });

    test('a failing update is reported', () async {
      build(signedIn: user());
      whenCalling(Invocation.method(#set, null))
          .on(firestore.collection('users').doc('uid-1'))
          .thenThrow(FirebaseAuthException(code: 'requires-recent-login'));
      expect((await repo.updateDisplayName('Asha')).isSuccess, isFalse);

      build(signedIn: user());
      whenCalling(Invocation.method(#set, null))
          .on(firestore.collection('users').doc('uid-1'))
          .thenThrow(Exception('x'));
      expect((await repo.updateDisplayName('Asha')).isSuccess, isFalse);
    });

    test('stores a photo on the profile as a data URI', () async {
      build(signedIn: user());
      final dir = await Directory.systemTemp.createTemp('photo');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/p.jpg')..writeAsBytesSync([1, 2, 3]);
      expect((await repo.updateProfilePhoto(file)).isSuccess, isTrue);
      final doc = await firestore.collection('users').doc('uid-1').get();
      expect(doc.data()!['photoUrl'], startsWith('data:image/jpeg;base64,'));
    });

    test('a missing photo file is a generic failure', () async {
      build(signedIn: user());
      final r = await repo.updateProfilePhoto(File('/nope/missing.jpg'));
      expect(r.isSuccess, isFalse);
    });

    test('a Firebase error while saving a photo is mapped', () async {
      build(signedIn: user());
      whenCalling(Invocation.method(#reload, null))
          .on(auth.currentUser! as MockUser)
          .thenThrow(FirebaseAuthException(code: 'network-request-failed'));
      final dir = await Directory.systemTemp.createTemp('photo');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/p.jpg')..writeAsBytesSync([1]);
      expect((await repo.updateProfilePhoto(file)).isSuccess, isFalse);
    });
  });

  group('Google', () {
    test('signs in and creates the profile', () async {
      final r = await repo.signInWithGoogle();
      expect(r.isSuccess, isTrue);
      expect((await firestore.collection('users').doc('uid-1').get()).exists,
          isTrue);
    });

    test('a missing ID token is a setup problem, not shown to the user',
        () async {
      google.idToken = null;
      final r = await repo.signInWithGoogle();
      r.when(
        success: (_) => fail('x'),
        failure: (f) {
          expect(f.code, 'missing-id-token');
          expect(f.userMessage, isNot(contains('SHA')));
        },
      );
    });

    for (final (code, text, mapped) in [
      (GoogleSignInExceptionCode.canceled, 'Google sign-in cancelled',
          AuthRepository.cancelledCode),
      (GoogleSignInExceptionCode.interrupted,
          'Google sign-in was interrupted. Please try again.', 'interrupted'),
      (GoogleSignInExceptionCode.uiUnavailable,
          'Google sign-in is unavailable right now. Try again later.',
          'uiUnavailable'),
      (GoogleSignInExceptionCode.clientConfigurationError,
          'Google sign-in is not available right now. Please try again, or continue with email.',
          'clientConfigurationError'),
      (GoogleSignInExceptionCode.unknownError,
          'Google sign-in is not available right now. Please try again, or continue with email.',
          'unknownError'),
    ]) {
      test('${code.name} reads "$text"', () async {
        google.failWith = code;
        final r = await repo.signInWithGoogle();
        r.when(
          success: (_) => fail('x'),
          failure: (f) {
            expect(f.userMessage, text);
            expect(f.code, mapped);
          },
        );
      });
    }

    test('a Firebase error is mapped', () async {
      whenCalling(Invocation.method(#signInWithCredential, null))
          .on(auth)
          .thenThrow(FirebaseAuthException(code: 'network-request-failed'));
      final r = await repo.signInWithGoogle();
      r.when(
        success: (_) => fail('x'),
        failure: (f) => expect(f.code, 'network-request-failed'),
      );
    });

    test('an unexpected error is generic', () async {
      whenCalling(Invocation.method(#signInWithCredential, null))
          .on(auth)
          .thenThrow(Exception('x'));
      expect((await repo.signInWithGoogle()).isSuccess, isFalse);
    });
  });

  group('Apple', () {
    test('signs in and keeps the name Apple only sends once', () async {
      final r = await repo.signInWithApple();
      expect(r.isSuccess, isTrue);
      final doc = await firestore.collection('users').doc('uid-1').get();
      expect(doc.data()!['displayName'], 'Ana Lee');
    });

    test('works when Apple sends no name', () async {
      apple
        ..given = null
        ..family = '';
      expect((await repo.signInWithApple()).isSuccess, isTrue);
    });

    test('backing out is a cancel, not an error', () async {
      apple.failWith = const SignInWithAppleAuthorizationException(
        code: AuthorizationErrorCode.canceled,
        message: 'cancelled',
      );
      final r = await repo.signInWithApple();
      r.when(
        success: (_) => fail('x'),
        failure: (f) => expect(f.code, AuthRepository.cancelledCode),
      );
    });

    test('another Apple failure is plain', () async {
      apple.failWith = const SignInWithAppleAuthorizationException(
        code: AuthorizationErrorCode.failed,
        message: 'failed',
      );
      final r = await repo.signInWithApple();
      r.when(
        success: (_) => fail('x'),
        failure: (f) => expect(f.userMessage, contains('did not complete')),
      );
    });

    test('Firebase and unexpected errors are handled', () async {
      whenCalling(Invocation.method(#signInWithCredential, null))
          .on(auth)
          .thenThrow(FirebaseAuthException(code: 'invalid-credential'));
      expect((await repo.signInWithApple()).isSuccess, isFalse);

      apple.failWith = StateError('x');
      expect((await repo.signInWithApple()).isSuccess, isFalse);
    });
  });

  group('session', () {
    test('exposes the user and auth changes', () async {
      expect(repo.currentUser, isNull);
      build(signedIn: user());
      expect(repo.currentUser?.uid, 'uid-1');
      expect(repo.authStateChanges(), isA<Stream<User?>>());
    });

    test('signing out survives Google already being signed out', () async {
      build(signedIn: user());
      google.signOutFails = true;
      await repo.signOut();
      expect(auth.currentUser, isNull);
    });
  });

  group('email verification gate', () {
    test('only unverified password accounts are gated', () {
      expect(AuthRepository.requiresEmailVerification(null), isFalse);
      expect(AuthRepository.requiresEmailVerification(user()), isTrue);
      expect(
          AuthRepository.requiresEmailVerification(user(verified: true)), isFalse);
    });
  });
}

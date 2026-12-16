import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../../core/utils/email_address.dart';
import '../../core/constants/app_constants.dart';
import '../../core/utils/result.dart';
import '../../models/app_user_model.dart';
import 'default_categories.dart';
import '../../core/utils/app_log.dart';

/// Wraps FirebaseAuth + platform-native sign-in SDKs behind one clean API.
/// The UI/state layer never touches FirebaseAuth or GoogleSignIn directly.
class AuthRepository {
  final fb.FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  Future<void>? _googleSignInReady;

  AuthRepository({
    fb.FirebaseAuth? auth,
    FirebaseFirestore? firestore,
  })  : _auth = auth ?? fb.FirebaseAuth.instance,
        _firestore = firestore ?? FirebaseFirestore.instance;

  /// Prefer [userChanges] so displayName / photoURL updates refresh the UI.
  Stream<fb.User?> authStateChanges() => _auth.userChanges();

  fb.User? get currentUser => _auth.currentUser;

  /// google_sign_in 7.x requires a one-time [GoogleSignIn.initialize] before
  /// [GoogleSignIn.authenticate]. On Android, a web OAuth client
  /// (`client_type: 3`) must exist in `google-services.json` so the plugin
  /// can resolve `serverClientId` automatically.
  Future<void> _ensureGoogleSignInInitialized() {
    return _googleSignInReady ??= GoogleSignIn.instance.initialize();
  }

  /// Google Sign-In (primary flow on Android/iOS).
  /// Uses the singleton GoogleSignIn.instance from google_sign_in 7.x.
  Future<Result<fb.User>> signInWithGoogle() async {
    try {
      await _ensureGoogleSignInInitialized();
      final googleUser = await GoogleSignIn.instance.authenticate();
      final googleAuth = googleUser.authentication;
      final idToken = googleAuth.idToken;
      if (idToken == null) {
        // The cause (a missing SHA fingerprint or web client) is for the
        // developer: it goes to the log, not to the user.
        appLog('Google Sign-In returned no ID token: check SHA-1/SHA-256 and '
            'the web OAuth client in google-services.json');
        return Result.failure(
          const AppFailure(_googleUnavailable, code: 'missing-id-token'),
        );
      }
      // Access token is optional for Firebase Auth; ID token is required.
      final authz = await googleUser.authorizationClient
          .authorizationForScopes(['email', 'profile']);
      final credential = fb.GoogleAuthProvider.credential(
        accessToken: authz?.accessToken,
        idToken: idToken,
      );
      final userCred = await _auth.signInWithCredential(credential);
      await _ensureUserDocument(userCred.user!);
      return Result.success(userCred.user!);
    } on GoogleSignInException catch (e) {
      appLog('Google sign-in: ${e.code.name} ${e.description ?? ''}');
      return Result.failure(AppFailure(
        _mapGoogleSignInError(e),
        code: e.code == GoogleSignInExceptionCode.canceled
            ? cancelledCode
            : e.code.name,
      ));
    } on fb.FirebaseAuthException catch (e) {
      return Result.failure(AppFailure(_mapAuthError(e), code: e.code));
    } catch (e) {
      return Result.failure(AppFailure.fromException(e));
    }
  }

  /// Sign in with Apple (required on iOS by App Store guidelines whenever
  /// another third-party login, like Google, is offered).
  Future<Result<fb.User>> signInWithApple() async {
    try {
      final rawNonce = _generateNonce();
      final hashedNonce = sha256.convert(utf8.encode(rawNonce)).toString();

      final appleCredential = await SignInWithApple.getAppleIDCredential(
        scopes: [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
        nonce: hashedNonce,
      );

      final oauthCredential = fb.OAuthProvider('apple.com').credential(
        idToken: appleCredential.identityToken,
        rawNonce: rawNonce,
      );

      final userCred = await _auth.signInWithCredential(oauthCredential);

      // Apple only returns the name on first sign-in; persist it then.
      final displayName = [
        appleCredential.givenName,
        appleCredential.familyName,
      ].where((s) => s != null && s.isNotEmpty).join(' ');

      await _ensureUserDocument(
        userCred.user!,
        fallbackDisplayName: displayName.isNotEmpty ? displayName : null,
      );
      return Result.success(userCred.user!);
    } on SignInWithAppleAuthorizationException catch (e) {
      if (e.code == AuthorizationErrorCode.canceled) {
        return Result.failure(
          const AppFailure('Apple sign-in cancelled', code: cancelledCode),
        );
      }
      appLog('Apple sign-in: ${e.code.name}');
      return Result.failure(
        const AppFailure('Apple sign-in did not complete. Please try again.'),
      );
    } on fb.FirebaseAuthException catch (e) {
      return Result.failure(AppFailure(_mapAuthError(e), code: e.code));
    } catch (e) {
      return Result.failure(AppFailure.fromException(e));
    }
  }

  /// Email/password fallback — sign up.
  Future<Result<fb.User>> signUpWithEmail(String email, String password) async {
    try {
      final cred = await _auth.createUserWithEmailAndPassword(
        email: normalizeEmail(email),
        password: password,
      );
      final user = cred.user!;

      // Send the link BEFORE any Firestore work. Creating the account signs
      // the user in immediately, so the app is already on the verification
      // screen by now — and _ensureUserDocument awaits server acknowledgement
      // of its writes, which stalls on a poor connection. Doing that first
      // would delay, or entirely skip, the one thing the user is waiting for.
      await _trySendVerification(user);

      await _ensureUserDocument(user);
      return Result.success(user);
    } on fb.FirebaseAuthException catch (e) {
      return Result.failure(AppFailure(_mapAuthError(e), code: e.code));
    } catch (e) {
      return Result.failure(AppFailure.fromException(e));
    }
  }

  /// Email/password fallback — sign in.
  Future<Result<fb.User>> signInWithEmail(String email, String password) async {
    try {
      final cred = await _auth.signInWithEmailAndPassword(
        email: normalizeEmail(email),
        password: password,
      );
      await _ensureUserDocument(cred.user!);
      return Result.success(cred.user!);
    } on fb.FirebaseAuthException catch (e) {
      return Result.failure(AppFailure(_mapAuthError(e), code: e.code));
    } catch (e) {
      return Result.failure(AppFailure.fromException(e));
    }
  }

  /// uid of the account the verification link was last sent to, so the
  /// verification screen can avoid sending a duplicate — or step in when the
  /// send at sign-up never happened.
  String? _verificationSentForUid;

  bool hasSentVerificationFor(String uid) => _verificationSentForUid == uid;

  /// Sends the link without failing the caller. The error is logged rather
  /// than swallowed, because a silent failure here looks exactly like a
  /// working app that sends no email.
  Future<bool> _trySendVerification(fb.User user) async {
    try {
      await user.sendEmailVerification();
      _verificationSentForUid = user.uid;
      return true;
    } catch (e) {
      appLog('Could not send the verification email: $e');
      return false;
    }
  }

  /// True when this account signed up with email/password. Google and Apple
  /// vouch for the address themselves, so they are never asked to verify.
  static bool requiresEmailVerification(fb.User? user) {
    if (user == null) return false;
    final usesPassword =
        user.providerData.any((p) => p.providerId == 'password');
    return usesPassword && !user.emailVerified;
  }

  /// Re-sends the verification link. Firebase rate-limits this, which surfaces
  /// as a user-facing message rather than a crash.
  Future<Result<void>> sendEmailVerification() async {
    try {
      final user = _auth.currentUser;
      if (user == null) {
        return Result.failure(const AppFailure('You are not signed in.'));
      }
      if (user.emailVerified) return Result.success(null);
      await user.sendEmailVerification();
      _verificationSentForUid = user.uid;
      return Result.success(null);
    } on fb.FirebaseAuthException catch (e) {
      return Result.failure(AppFailure(_mapAuthError(e), code: e.code));
    } catch (e) {
      return Result.failure(AppFailure.fromException(e));
    }
  }

  /// Pulls the latest state from Firebase and reports whether the address is
  /// now verified. The local `currentUser` caches `emailVerified`, so it only
  /// changes after a reload.
  Future<Result<bool>> refreshEmailVerification() async {
    try {
      final user = _auth.currentUser;
      if (user == null) {
        return Result.failure(const AppFailure('You are not signed in.'));
      }
      await user.reload();
      return Result.success(_auth.currentUser?.emailVerified ?? false);
    } on fb.FirebaseAuthException catch (e) {
      return Result.failure(AppFailure(_mapAuthError(e), code: e.code));
    } catch (e) {
      return Result.failure(AppFailure.fromException(e));
    }
  }

  /// Wording for a failed password-reset request.
  ///
  /// Separate from [_mapAuthError] because the reset screen asks the user to
  /// correct the address, where sign-in just reports the attempt failed.
  ///
  /// Note: Firebase only reports `user-not-found` when *Email enumeration
  /// protection* is disabled in the console. With it enabled — the default —
  /// unknown addresses return success and this message never appears.
  static String passwordResetErrorMessage(String code) {
    switch (code) {
      case 'user-not-found':
        return 'Please enter a registered email address.';
      case 'invalid-email':
        return 'Please enter a valid email address.';
      case 'missing-email':
        return 'Please enter your email address.';
      case 'too-many-requests':
        return 'Too many attempts. Please wait a minute and try again.';
      case 'network-request-failed':
        return 'Network error. Check your connection and try again.';
      default:
        return 'Could not send the reset link. Please try again.';
    }
  }

  Future<Result<void>> sendPasswordReset(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: normalizeEmail(email));
      return Result.success(null);
    } on fb.FirebaseAuthException catch (e) {
      return Result.failure(
        AppFailure(passwordResetErrorMessage(e.code), code: e.code),
      );
    } catch (e) {
      return Result.failure(AppFailure.fromException(e));
    }
  }

  /// Updates display name in Firebase Auth + Firestore user profile.
  Future<Result<void>> updateDisplayName(String name) async {
    final user = _auth.currentUser;
    if (user == null) {
      return Result.failure(const AppFailure('No signed-in user.', code: 'no-user'));
    }
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      return Result.failure(
        const AppFailure('Name cannot be empty.', code: 'empty-name'),
      );
    }
    if (trimmed.length > 60) {
      return Result.failure(
        const AppFailure('Name is too long (max 60 characters).', code: 'name-too-long'),
      );
    }
    try {
      await user.updateDisplayName(trimmed);
      await _firestore.collection(FirestoreCollections.users).doc(user.uid).set(
        {'displayName': trimmed},
        SetOptions(merge: true),
      );
      await user.reload();
      return Result.success(null);
    } on fb.FirebaseAuthException catch (e) {
      return Result.failure(AppFailure(_mapAuthError(e), code: e.code));
    } catch (e) {
      return Result.failure(AppFailure.fromException(e));
    }
  }

  /// Uploads a profile photo as Base64 and updates Auth + Firestore.
  Future<Result<void>> updateProfilePhoto(File imageFile) async {
    final user = _auth.currentUser;
    if (user == null) {
      return Result.failure(const AppFailure('No signed-in user.', code: 'no-user'));
    }
    try {
      final bytes = await imageFile.readAsBytes();
      final base64String = 'data:image/jpeg;base64,${base64Encode(bytes)}';

      // We only save Base64 to Firestore. Firebase Auth photoURL may reject large data URIs.
      await _firestore.collection(FirestoreCollections.users).doc(user.uid).set(
        {'photoUrl': base64String},
        SetOptions(merge: true),
      );
      await user.reload();
      return Result.success(null);
    } on fb.FirebaseAuthException catch (e) {
      return Result.failure(AppFailure(_mapAuthError(e), code: e.code));
    } catch (e) {
      return Result.failure(AppFailure.fromException(e));
    }
  }

  Future<void> signOut() async {
    await Future.wait([
      _auth.signOut(),
      GoogleSignIn.instance.signOut().catchError((_) => null),
    ]);
  }

  Future<void> _ensureUserDocument(
    fb.User user, {
    String? fallbackDisplayName,
  }) async {
    final ref = _firestore.collection(FirestoreCollections.users).doc(user.uid);
    final snap = await ref.get();
    if (!snap.exists) {
      final profile = AppUserModel(
        uid: user.uid,
        email: user.email,
        displayName: user.displayName ?? fallbackDisplayName,
        photoUrl: user.photoURL,
        createdAt: DateTime.now(),
      );
      await ref.set(profile.toMap());
      await _seedDefaultCategories(user.uid);
    }
  }

  Future<void> _seedDefaultCategories(String uid) =>
      seedDefaultCategories(_firestore, uid);

  String _generateNonce([int length = 32]) {
    const charset =
        '0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._';
    final random = Random.secure();
    return List.generate(length, (_) => charset[random.nextInt(charset.length)])
        .join();
  }

  /// What the user is told when Google sign-in cannot work on this device.
  /// Setup problems (SHA fingerprints, OAuth clients) are logged, not shown.
  static const _googleUnavailable =
      'Google sign-in is not available right now. Please try again, or '
      'continue with email.';

  /// The code that marks the user backing out of a sign-in. It is not an
  /// error: the login screen says "cancelled" and nothing more.
  static const cancelledCode = 'canceled';

  String _mapGoogleSignInError(GoogleSignInException e) {
    switch (e.code) {
      case GoogleSignInExceptionCode.canceled:
        return 'Google sign-in cancelled';
      case GoogleSignInExceptionCode.interrupted:
        return 'Google sign-in was interrupted. Please try again.';
      case GoogleSignInExceptionCode.uiUnavailable:
        return 'Google sign-in is unavailable right now. Try again later.';
      case GoogleSignInExceptionCode.clientConfigurationError:
      case GoogleSignInExceptionCode.providerConfigurationError:
      default:
        return _googleUnavailable;
    }
  }

  String _mapAuthError(fb.FirebaseAuthException e) {
    switch (e.code) {
      case 'user-not-found':
        return 'No account found with this email.';
      case 'wrong-password':
      case 'invalid-credential':
        return 'Incorrect email or password.';
      case 'email-already-in-use':
        return 'An account already exists with this email.';
      case 'weak-password':
        return 'Please choose a stronger password (min. 6 characters).';
      case 'invalid-email':
        return 'Please enter a valid email address.';
      case 'requires-recent-login':
        return 'Please sign in again to continue.';
      case 'missing-id-token':
        return 'Google confirmation failed. Check SHA fingerprints in Firebase and try again.';
      case 'too-many-requests':
        return 'Too many attempts. Please wait a minute and try again.';
      case 'network-request-failed':
        return 'Network error. Check your connection and try again.';
      case 'canceled':
        return 'Sign-in was canceled.';
      default:
        return 'Authentication failed. Please try again.';
    }
  }
}

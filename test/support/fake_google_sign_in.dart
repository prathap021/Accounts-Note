import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

/// A Google sign-in that succeeds at once, with no system UI.
class FakeGoogleSignIn extends GoogleSignInPlatform
    with MockPlatformInterfaceMixin {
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

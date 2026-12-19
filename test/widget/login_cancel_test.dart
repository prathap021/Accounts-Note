import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/core/utils/result.dart';
import 'package:accounts_note/data/repositories/auth_repository.dart';
import 'package:accounts_note/features/auth/login_screen.dart';
import 'package:accounts_note/providers/auth_provider.dart';

class _GoogleOutcome implements AuthRepository {
  _GoogleOutcome(this.failure);
  final AppFailure failure;

  @override
  Future<Result<fb.User>> signInWithGoogle() async => Result.failure(failure);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<void> tapGoogle(WidgetTester tester, AppFailure failure) async {
    tester.view.physicalSize = const Size(1800, 3000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(_GoogleOutcome(failure)),
        ],
        child: const MaterialApp(home: LoginScreen()),
      ),
    );
    await tester.tap(find.text('Continue with Google'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('cancelling Google sign-in says so, with no setup details', (
    tester,
  ) async {
    await tapGoogle(
      tester,
      const AppFailure(
        'Google sign-in cancelled',
        code: AuthRepository.cancelledCode,
      ),
    );

    expect(find.text('Google sign-in cancelled'), findsOneWidget);
    expect(find.textContaining('SHA'), findsNothing);
    expect(find.byIcon(Icons.error_rounded), findsNothing);
    expect(find.byIcon(Icons.info_outline_rounded), findsOneWidget);
  });

  testWidgets('a real failure is still shown as an error', (tester) async {
    await tapGoogle(tester, const AppFailure('Something broke', code: 'x'));

    expect(find.text('Something broke'), findsOneWidget);
    expect(find.byIcon(Icons.error_rounded), findsOneWidget);
  });
}

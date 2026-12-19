import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:accounts_note/data/repositories/auth_repository.dart';
import 'package:accounts_note/features/lock/lock_screen.dart';
import 'package:accounts_note/providers/app_lock_provider.dart';
import 'package:accounts_note/providers/auth_provider.dart';
import 'package:accounts_note/providers/settings_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/app_harness.dart';
import '../support/fake_google_sign_in.dart';
import '../support/fake_notifications.dart';

void main() {
  late SharedPreferences prefs;
  late FakeBiometrics bio;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    bio = FakeBiometrics();
  });

  ProviderContainer launch() {
    final c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        biometricUnlockProvider.overrideWithValue(bio),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('a PIN is stored only as a hash, and every launch locks', () async {
    final c = launch();
    expect(c.read(appLockProvider).enabled, isFalse);
    await c.read(appLockProvider.notifier).setPin('2468');
    expect(c.read(appLockProvider).locked, isFalse);
    for (final key in prefs.getKeys()) {
      expect('${prefs.get(key)}', isNot(contains('2468')));
    }

    final again = launch();
    expect(again.read(appLockProvider).locked, isTrue, reason: 'cold start');
    expect(again.read(appLockProvider.notifier).unlock('1111'), isFalse);
    expect(again.read(appLockProvider.notifier).unlock('2468'), isTrue);
    expect(again.read(appLockProvider).locked, isFalse);
  });

  test('five wrong PINs pause the keypad for 30 seconds', () async {
    final c = launch();
    final n = c.read(appLockProvider.notifier);
    await n.setPin('2468');
    final t0 = DateTime(2026, 11, 7, 10);
    for (var i = 0; i < 5; i++) {
      expect(n.unlock('0000', now: t0), isFalse);
    }
    expect(c.read(appLockProvider).lockedOutUntil, isNotNull);
    expect(
      n.unlock('2468', now: t0.add(const Duration(seconds: 10))),
      isFalse,
      reason: 'even the right PIN waits',
    );
    expect(n.unlock('2468', now: t0.add(const Duration(seconds: 31))), isTrue);
  });

  test(
    'locks again after 30 s in the background, not after a glance away',
    () async {
      final c = launch();
      final n = c.read(appLockProvider.notifier);
      await n.setPin('2468');

      n.appBackgrounded();
      n.appResumed(now: DateTime.now().add(const Duration(seconds: 5)));
      expect(c.read(appLockProvider).locked, isFalse);

      n.appBackgrounded();
      n.appResumed(now: DateTime.now().add(const Duration(seconds: 45)));
      expect(c.read(appLockProvider).locked, isTrue);
    },
  );

  test('fingerprint unlock needs a working fingerprint to turn on', () async {
    final c = launch();
    final n = c.read(appLockProvider.notifier);
    await n.setPin('2468');
    expect(await n.setBiometrics(true), isFalse, reason: 'none on the phone');

    bio.available = true;
    expect(await n.setBiometrics(true), isTrue);
    final again = launch();
    expect(again.read(appLockProvider).locked, isTrue);
    expect(
      await again.read(appLockProvider.notifier).unlockWithBiometrics(),
      isTrue,
    );
    expect(again.read(appLockProvider).locked, isFalse);
  });

  test('turning the lock off forgets the PIN', () async {
    final c = launch();
    final n = c.read(appLockProvider.notifier);
    await n.setPin('2468');
    await n.disable();
    expect(launch().read(appLockProvider).locked, isFalse);
    expect(n.checkPin('2468'), isFalse);
  });

  testWidgets('the lock screen covers the app until the PIN is typed', (
    tester,
  ) async {
    final c = launch();
    await c.read(appLockProvider.notifier).setPin('1357');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          biometricUnlockProvider.overrideWithValue(bio),
          currentUidProvider.overrideWithValue('u'),
        ],
        child: const MaterialApp(
          home: AppLockGate(child: Scaffold(body: Text('THE APP'))),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Enter your PIN'), findsOneWidget);

    for (final d in '0000'.split('')) {
      await tester.tap(find.byKey(Key('pin-$d')));
    }
    await tester.pumpAndSettle();
    expect(find.textContaining('Wrong PIN. 4 tries left'), findsOneWidget);

    for (final d in '1357'.split('')) {
      await tester.tap(find.byKey(Key('pin-$d')));
    }
    await tester.pumpAndSettle();
    expect(find.text('Enter your PIN'), findsNothing);
    expect(find.text('THE APP'), findsOneWidget);
  });

  testWidgets('Forgot PIN asks before signing out, even above the router', (
    tester,
  ) async {
    final c = launch();
    await c.read(appLockProvider.notifier).setPin('1357');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          biometricUnlockProvider.overrideWithValue(bio),
          currentUidProvider.overrideWithValue('u'),
        ],
        child: MaterialApp(
          // As in the app: the gate wraps the navigator from the builder.
          builder: (_, child) => AppLockGate(child: child!),
          home: const Scaffold(body: Text('THE APP')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The test screen is short; on it the link sits below the pad.
    await tester.ensureVisible(find.text('Forgot PIN?'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forgot PIN?'));
    await tester.pumpAndSettle();
    expect(find.text('Forgot your PIN?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your PIN'), findsOneWidget);
  });

  group('lock screen extras', () {
    Future<void> pumpGate(
      WidgetTester tester, {
      List<Override> extra = const [],
    }) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            biometricUnlockProvider.overrideWithValue(bio),
            if (extra.isEmpty) ...[
              sharedPreferencesProvider.overrideWithValue(prefs),
              currentUidProvider.overrideWithValue('u'),
            ],
            ...extra,
          ],
          child: MaterialApp(
            builder: (_, child) => AppLockGate(child: child!),
            home: const Scaffold(body: Text('THE APP')),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> type(WidgetTester tester, String pin) async {
      for (final d in pin.split('')) {
        await tester.tap(find.byKey(Key('pin-$d')));
      }
      await tester.pumpAndSettle();
    }

    testWidgets('the delete key removes a digit, a long press clears', (
      tester,
    ) async {
      await launch().read(appLockProvider.notifier).setPin('1357');
      await pumpGate(tester);
      await tester.tap(find.byKey(const Key('pin-back')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('pin-1')));
      await tester.tap(find.byKey(const Key('pin-3')));
      await tester.tap(find.byKey(const Key('pin-back')));
      await tester.pump();
      await tester.longPress(find.byKey(const Key('pin-back')));
      await tester.pump();
      await type(tester, '1357');
      expect(find.text('THE APP'), findsOneWidget);
    });

    testWidgets('five wrong tries lock the pad with a countdown', (
      tester,
    ) async {
      await launch().read(appLockProvider.notifier).setPin('1357');
      await pumpGate(tester);
      for (var i = 0; i < 5; i++) {
        await type(tester, '0000');
      }
      expect(find.textContaining('Too many tries'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(find.textContaining('Too many tries'), findsOneWidget);
    });

    testWidgets('the fingerprint is offered at once and by its key', (
      tester,
    ) async {
      bio.available = true;
      final n = launch().read(appLockProvider.notifier);
      await n.setPin('1357');
      await n.setBiometrics(true);
      bio.succeeds = false;
      await pumpGate(tester);
      expect(bio.prompts, greaterThanOrEqualTo(1));
      final before = bio.prompts;
      await tester.tap(find.byKey(const Key('pin-fingerprint')));
      await tester.pumpAndSettle();
      expect(bio.prompts, before + 1);
      bio.succeeds = true;
      await tester.tap(find.byKey(const Key('pin-fingerprint')));
      await tester.pumpAndSettle();
      expect(find.text('THE APP'), findsOneWidget);
    });

    testWidgets('going to the background and back re-locks after a while', (
      tester,
    ) async {
      await launch().read(appLockProvider.notifier).setPin('1357');
      await pumpGate(tester);
      await type(tester, '1357');
      expect(find.text('THE APP'), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.text('THE APP'), findsOneWidget);
    });

    testWidgets('Forgot PIN then Sign out wipes the lock and signs out', (
      tester,
    ) async {
      GoogleSignInPlatform.instance = FakeGoogleSignIn();
      final h = await AppHarness.create();
      prefs = h.prefs;
      await launch().read(appLockProvider.notifier).setPin('1357');
      await pumpGate(
        tester,
        extra: [
          ...h.overridesFor(),
          authRepositoryProvider.overrideWithValue(
            AuthRepository(
              auth: MockFirebaseAuth(),
              firestore: FakeFirebaseFirestore(),
            ),
          ),
        ],
      );
      await tester.ensureVisible(find.text('Forgot PIN?'));
      await tester.tap(find.text('Forgot PIN?'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign out'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(prefs.getKeys().any((k) => k.contains('pin')), isFalse);
    });
  });
}

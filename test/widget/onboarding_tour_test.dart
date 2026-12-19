import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:accounts_note/features/onboarding/onboarding_screen.dart';
import 'package:accounts_note/providers/settings_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: const MaterialApp(home: OnboardingScreen()),
      ),
    );
  }

  testWidgets('Next walks the four pages and ends on Acknowledge', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Welcome to\nAccounts Note'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Record every\nentry'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Plan and\nunderstand'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Privacy first'), findsOneWidget);
    expect(find.text('Acknowledge'), findsOneWidget);
    expect(find.text('Skip'), findsNothing);
  });

  testWidgets('Skip leaves the tour but not the privacy page', (tester) async {
    await pump(tester);

    await tester.tap(find.byKey(const Key('onboarding-skip')));
    await tester.pumpAndSettle();

    expect(find.text('Privacy first'), findsOneWidget);
    expect(find.text('Acknowledge'), findsOneWidget);
    expect(
      prefs.getBool('has_seen_onboarding'),
      isNot(true),
      reason: 'skipping is not agreeing: Acknowledge still has to be tapped',
    );
  });

  testWidgets(
    'Acknowledge asks for the currency, records consent, goes to login',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const OnboardingScreen()),
          GoRoute(
            path: '/login',
            builder: (_, _) => const Scaffold(body: Text('login page')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            deviceCountryProvider.overrideWithValue('US'),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.tap(find.byKey(const Key('onboarding-skip')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Acknowledge'));
      await tester.pumpAndSettle();
      expect(find.text('Set your currency'), findsOneWidget);

      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();

      expect(find.text('login page'), findsOneWidget);
      expect(prefs.getBool('app_has_seen_onboarding'), isTrue);
    },
  );
}

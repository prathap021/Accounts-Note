import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'providers/settings_provider.dart';
import 'package:flutter_displaymode/flutter_displaymode.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';

import 'core/router/app_router.dart';
import 'core/services/avatar_cache.dart';
import 'core/sync/background_sync.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/responsive.dart';
import 'core/utils/app_log.dart';
import 'features/lock/lock_screen.dart';
import 'firebase_options.dart';
import 'widgets/double_back_to_exit.dart';

void _configEasyLoading() {
  // Overlay colours are fixed at startup, before a theme exists, so the
  // loader uses a dark scrim that reads correctly in light and dark mode.
  EasyLoading.instance
    ..displayDuration = const Duration(milliseconds: 2000)
    ..loadingStyle = EasyLoadingStyle.custom
    ..backgroundColor = AppColors.ink
    ..indicatorColor = AppColors.primaryLight
    ..textColor = Colors.white
    ..maskColor = AppColors.ink.withValues(alpha: 0.35)
    ..maskType = EasyLoadingMaskType.custom
    ..indicatorSize = 40.0
    ..radius = AppRadii.card
    ..contentPadding = const EdgeInsets.symmetric(
      horizontal: AppSpacing.xl,
      vertical: AppSpacing.xl,
    )
    ..boxShadow = [
      BoxShadow(
        color: AppColors.ink.withValues(alpha: 0.2),
        blurRadius: 32,
        spreadRadius: 4,
        offset: const Offset(0, 16),
      )
    ]
    ..userInteractions = false
    ..dismissOnTap = false
    ..indicatorWidget = const SpinKitWave(
      color: AppColors.primaryLight,
      size: 30.0,
    );
}

/// Asks for the screen's fastest refresh rate (90 or 120 Hz where the phone
/// has it). Several Android skins, MIUI among them, keep apps at 60 Hz
/// unless they ask, which makes scrolling look less smooth than the rest of
/// the phone. Same resolution, only the rate changes; on a 60 Hz screen this
/// does nothing.
Future<void> _useHighestRefreshRate() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  try {
    await FlutterDisplayMode.setHighRefreshRate();
  } catch (e) {
    appLog('Refresh rate unchanged: $e');
  }
}

Future<void> main() async {
  _configEasyLoading();
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    // The only images are avatars and receipt photos, both decoded small; a
    // lower ceiling than the 100 MB default keeps memory in check on
    // low-end phones.
    PaintingBinding.instance.imageCache.maximumSizeBytes = 48 << 20;

    // Everything the first frame needs, started together rather than one
    // after another: none of these depend on each other, and a cold start
    // only waits for the slowest of them. All local; no network.
    final startup = await Future.wait<Object?>([
      SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]),
      // The UI is served from Hive, so it must be ready before the first
      // frame.
      Hive.initFlutter(),
      // Profile photos live on disk too, so a cold start with no network
      // still paints the user's picture instead of an empty circle.
      AvatarCache.instance.init(),
      Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform),
      SharedPreferences.getInstance(),
      // Registers the background isolate entry point. Must happen before
      // any task is scheduled, which is only after sign-in.
      BackgroundSync.initialize(),
    ]);
    final prefs = startup[4] as SharedPreferences;

    // Firestore offline persistence: reads/writes work with no network and
    // sync automatically once connectivity returns. Unlimited cache keeps
    // the full transaction history available offline.
    FirebaseFirestore.instance.settings = const Settings(
      persistenceEnabled: true,
      cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
    );

    if (!kDebugMode) {
      FlutterError.onError = FirebaseCrashlytics.instance.recordFlutterFatalError;
      PlatformDispatcher.instance.onError = (error, stack) {
        FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
        return true;
      };
    } else {
      FlutterError.onError = (details) {
        FlutterError.presentError(details);
        debugPrint('Flutter Error: ${details.exception}\n${details.stack}');
      };
      PlatformDispatcher.instance.onError = (error, stack) {
        debugPrint('Platform Error: $error\n$stack');
        return true;
      };
    }

    // Not needed for the first frame.
    unawaited(
      FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(!kDebugMode),
    );

    runApp(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
        child: const AccountsNoteApp(),
      ),
    );
    unawaited(_useHighestRefreshRate());
  }, (error, stack) {
    if (!kDebugMode) {
      FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
    } else {
      debugPrint('Uncaught error: $error\n$stack');
    }
  });
}

class AccountsNoteApp extends ConsumerWidget {
  const AccountsNoteApp({super.key});

  /// The two themes, built once per screen size rather than on every
  /// rebuild: building a ThemeData is not free, and a new one makes every
  /// widget that reads the theme rebuild too. Rebuilt each time in debug
  /// builds, so hot reload picks up theme edits.
  static ({Size size, ThemeData light, ThemeData dark})? _themes;

  static ({Size size, ThemeData light, ThemeData dark}) _themesFor(Size size) {
    final cached = _themes;
    if (!kDebugMode && cached != null && cached.size == size) return cached;
    return _themes = (
      size: size,
      light: AppTheme.light(),
      dark: AppTheme.dark(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    // Only the theme mode: watching all settings rebuilt the whole app, every
    // screen included, whenever any setting changed (hiding amounts on Home,
    // a reminder time, the currency).
    final themeMode = ref.watch(settingsProvider.select((s) => s.themeMode));

    // Establishes the scale factors before any theme or screen is built, so
    // sizes are proportional to the device rather than fixed to one phone.
    return ScreenUtilInit(
      designSize: Responsive.designSize,
      // Text scales by the smaller axis, so it grows on big screens without
      // overflowing tall, narrow ones.
      minTextAdapt: true,
      splitScreenMode: true,
      builder: (context, _) {
        final themes = _themesFor(MediaQuery.sizeOf(context));
        return MaterialApp.router(
          title: 'Accounts Note',
          debugShowCheckedModeBanner: false,
          theme: themes.light,
          darkTheme: themes.dark,
          themeMode: themeMode,
          routerConfig: router,
          onNavigationNotification: claimEveryBack,
          // The app lock sits over every screen; EasyLoading over that.
          //
          // The phone's font size is honoured up to 1.3×: beyond that, fixed
          // rows (tab labels, chips, amounts beside their labels) clip or
          // overflow, which reads worse than slightly smaller text.
          builder: (context, child) => MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            // Packages still built on the SDK's old Material library (the
            // calendar, charts, loading overlay) read their theme from it.
            // Temporary: drop it once those packages move to material_ui.
            // ignore: deprecated_member_use
            child: MaterialUiCompatibilityBridge(
              child: EasyLoading.init()(
                context,
                AppLockGate(child: child ?? const SizedBox.shrink()),
              ),
            ),
          ),
        );
      },
    );
  }
}

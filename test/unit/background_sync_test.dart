import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';
import 'package:workmanager_android/workmanager_android.dart';
import 'package:workmanager_platform_interface/workmanager_platform_interface.dart';
import 'package:accounts_note/core/sync/background_sync.dart';

/// Stands in for the Android WorkManager bridge. It extends the Android
/// implementation so the plugin keeps it instead of picking its own.
class _FakeWork extends WorkmanagerAndroid {
  final calls = <String>[];
  bool fail = false;

  void _do(String name) {
    calls.add(name);
    if (fail) throw Exception('$name failed');
  }

  @override
  Future<void> initialize(
    Function callbackDispatcher, {
    bool isInDebugMode = false,
  }) async => _do('initialize');

  @override
  Future<void> registerPeriodicTask(
    String uniqueName,
    String taskName, {
    Duration? frequency,
    Duration? flexInterval,
    Map<String, dynamic>? inputData,
    Duration? initialDelay,
    Constraints? constraints,
    ExistingPeriodicWorkPolicy? existingWorkPolicy,
    BackoffPolicy? backoffPolicy,
    Duration? backoffPolicyDelay,
    String? tag,
    ForegroundServiceConfig? foregroundServiceConfig,
  }) async => _do('periodic:$uniqueName:$taskName');

  @override
  Future<void> registerOneOffTask(
    String uniqueName,
    String taskName, {
    Map<String, dynamic>? inputData,
    Duration? initialDelay,
    Constraints? constraints,
    ExistingWorkPolicy? existingWorkPolicy,
    BackoffPolicy? backoffPolicy,
    Duration? backoffPolicyDelay,
    String? tag,
    OutOfQuotaPolicy? outOfQuotaPolicy,
    ForegroundServiceConfig? foregroundServiceConfig,
    bool expedited = false,
  }) async => _do('oneoff:$uniqueName:$taskName');

  @override
  Future<void> cancelAll() async => _do('cancelAll');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _FakeWork work;

  setUp(() {
    work = _FakeWork();
    WorkmanagerPlatform.instance = work;
    SharedPreferences.setMockInitialValues({});
  });

  test('initialises the plugin with the dispatcher', () async {
    await BackgroundSync.initialize();
    expect(work.calls, ['initialize']);
  });

  test('registers the periodic catch-up and the offline one-off', () async {
    await BackgroundSync.registerPeriodic();
    await BackgroundSync.scheduleWhenOnline();
    expect(work.calls, [
      'periodic:${BackgroundSync.periodicUniqueName}:${BackgroundSync.refreshTaskId}',
      'oneoff:${BackgroundSync.oneOffUniqueName}:${BackgroundSync.processingTaskId}',
    ]);
  });

  test('cancelling clears everything', () async {
    await BackgroundSync.cancelAll();
    expect(work.calls, ['cancelAll']);
  });

  test('platform failures are swallowed', () async {
    work.fail = true;
    await BackgroundSync.registerPeriodic();
    await BackgroundSync.scheduleWhenOnline();
    await BackgroundSync.cancelAll();
    expect(work.calls, hasLength(3));
  });

  test('the foreground flag is stored for the background isolate', () async {
    await BackgroundSync.setAppInForeground(true);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('app_in_foreground'), isTrue);
    await BackgroundSync.setAppInForeground(false);
    expect(prefs.getBool('app_in_foreground'), isFalse);
  });

  test('the background run stands down while the app is open', () async {
    SharedPreferences.setMockInitialValues({'app_in_foreground': true});
    expect(await BackgroundSync.runIsolatedSync('t'), isTrue);
  });

  test('the background run asks to retry when Firebase cannot start', () async {
    // Linux has no Firebase options, so initialisation throws.
    expect(await BackgroundSync.runIsolatedSync('t'), isFalse);
  });

  test('the dispatcher registers a task handler', () {
    backgroundSyncDispatcher();
  });
}

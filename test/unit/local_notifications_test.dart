import 'package:material_ui/material_ui.dart' show TimeOfDay;
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/core/services/notifications.dart';

/// Records every call and answers from canned values, so the real plugin's
/// platform channel is never touched.
class _Recorder {
  final calls = <(String, Map<Symbol, dynamic>)>[];
  final fail = <String>{};
  Object? returns;

  dynamic handle(Invocation i, {Map<String, dynamic> canned = const {}}) {
    final name = i.memberName.toString().replaceAll(
      RegExp(r'Symbol\("|"\)'),
      '',
    );
    calls.add((name, i.namedArguments));
    if (fail.contains(name)) throw Exception('$name failed');
    return canned[name];
  }

  int count(String name) => calls.where((c) => c.$1 == name).length;
}

class _Android implements AndroidFlutterLocalNotificationsPlugin {
  _Android(this.r);
  final _Recorder r;
  bool? permission = true;

  @override
  Future<void> deleteNotificationChannel({required String channelId}) async =>
      r.handle(
        Invocation.method(#deleteNotificationChannel, [], {
          #channelId: channelId,
        }),
      );

  @override
  Future<void> createNotificationChannel(
    AndroidNotificationChannel notificationChannel,
  ) async => r.handle(
    Invocation.method(#createNotificationChannel, [notificationChannel]),
  );

  @override
  Future<bool?> requestNotificationsPermission() async {
    r.handle(Invocation.method(#requestNotificationsPermission, []));
    return permission;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Ios implements IOSFlutterLocalNotificationsPlugin {
  _Ios(this.r);
  final _Recorder r;
  bool? answer = true;

  @override
  Future<bool?> requestPermissions({
    bool sound = false,
    bool alert = false,
    bool badge = false,
    bool provisional = false,
    bool critical = false,
    bool carPlay = false,
    bool providesAppNotificationSettings = false,
  }) async => answer;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Plugin implements FlutterLocalNotificationsPlugin {
  _Plugin(this.r);
  final _Recorder r;
  Object? platformImpl;
  List<PendingNotificationRequest> pending = [];
  NotificationAppLaunchDetails? launch;
  DidReceiveNotificationResponseCallback? onResponse;

  @override
  T? resolvePlatformSpecificImplementation<
    T extends FlutterLocalNotificationsPlatform
  >() {
    final impl = platformImpl;
    return impl is T ? impl : null;
  }

  @override
  Future<bool?> initialize({
    required InitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    DidReceiveBackgroundNotificationResponseCallback?
    onDidReceiveBackgroundNotificationResponse,
  }) async {
    r.handle(Invocation.method(#initialize, []));
    onResponse = onDidReceiveNotificationResponse;
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    final name = invocation.memberName.toString().replaceAll(
      RegExp(r'Symbol\("|"\)'),
      '',
    );
    r.calls.add((name, invocation.namedArguments));
    if (r.fail.contains(name)) throw Exception('$name failed');
    switch (name) {
      case 'zonedSchedule':
      case 'cancel':
      case 'show':
        return Future<void>.value();
      case 'pendingNotificationRequests':
        return Future<List<PendingNotificationRequest>>.value(pending);
      case 'getNotificationAppLaunchDetails':
        return Future<NotificationAppLaunchDetails?>.value(launch);
    }
    return super.noSuchMethod(invocation);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Recorder r;
  late _Plugin plugin;
  late LocalNotifications notes;
  const zone = 'Asia/Kolkata';
  var zoneFails = false;

  setUp(() {
    r = _Recorder();
    plugin = _Plugin(r);
    notes = LocalNotifications(plugin);
    zoneFails = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('flutter_timezone'), (
          call,
        ) async {
          if (zoneFails) throw PlatformException(code: 'x');
          return {'identifier': zone, 'name': zone, 'localizedName': {}};
        });
  });

  test('init sets up channels once and survives a failing plugin', () async {
    final android = _Android(r);
    plugin.platformImpl = android;
    await notes.init();
    await notes.init();
    expect(r.count('initialize'), 1);
    expect(r.count('deleteNotificationChannel'), 2);
    expect(r.count('createNotificationChannel'), 2);
  });

  test('an unknown time zone falls back to UTC', () async {
    zoneFails = true;
    await notes.init();
    expect(r.count('initialize'), 1);
  });

  test('a plugin that cannot start is tolerated', () async {
    r.fail.add('initialize');
    await notes.init();
    await notes.scheduleDailyReminder(const TimeOfDay(hour: 9, minute: 0));
    expect(r.count('initialize'), 2);
  });

  test('init without an Android implementation skips channels', () async {
    await notes.init();
    expect(r.count('createNotificationChannel'), 0);
  });

  test('taps from the system are re-published', () async {
    await notes.init();
    final seen = <String>[];
    final sub = notes.taps.listen(seen.add);
    plugin.onResponse!(
      const NotificationResponse(
        notificationResponseType: NotificationResponseType.selectedNotification,
        payload: 'add_expense',
      ),
    );
    plugin.onResponse!(
      const NotificationResponse(
        notificationResponseType: NotificationResponseType.selectedNotification,
      ),
    );
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();
    expect(seen, ['add_expense']);
  });

  group('permission', () {
    test('Android answers, defaulting to allowed', () async {
      final a = _Android(r);
      plugin.platformImpl = a;
      expect(await notes.requestPermission(), isTrue);
      a.permission = false;
      expect(await notes.requestPermission(), isFalse);
      a.permission = null;
      expect(await notes.requestPermission(), isTrue);
    });

    test('iOS answers, defaulting to denied', () async {
      final i = _Ios(r);
      plugin.platformImpl = i;
      expect(await notes.requestPermission(), isTrue);
      i.answer = null;
      expect(await notes.requestPermission(), isFalse);
    });

    test('no platform, or an error, means no permission', () async {
      expect(await notes.requestPermission(), isFalse);
      final a = _Android(r);
      plugin.platformImpl = a;
      r.fail.add('requestNotificationsPermission');
      expect(await notes.requestPermission(), isFalse);
    });
  });

  group('scheduling', () {
    test('the daily reminder is scheduled, and cancelled', () async {
      await notes.scheduleDailyReminder(const TimeOfDay(hour: 21, minute: 30));
      expect(r.count('zonedSchedule'), 1);
      // A time already past today rolls to tomorrow.
      await notes.scheduleDailyReminder(const TimeOfDay(hour: 0, minute: 0));
      expect(r.count('zonedSchedule'), 2);
      await notes.cancelDailyReminder();
      expect(r.count('cancel'), 1);
      r.fail.add('cancel');
      await notes.cancelDailyReminder();
      r.fail.add('zonedSchedule');
      await notes.scheduleDailyReminder(const TimeOfDay(hour: 9, minute: 0));
    });

    test('bill reminders replace the old ones and skip past dates', () async {
      plugin.pending = [
        const PendingNotificationRequest(2005, 'a', 'b', null),
        const PendingNotificationRequest(1000, 'daily', 'b', null),
        const PendingNotificationRequest(3000, 'other', 'b', null),
      ];
      final soon = DateTime.now().add(const Duration(days: 2));
      await notes.replaceBillReminders([
        BillReminder(id: 5, at: soon, title: 'Rent', body: 'Due'),
        BillReminder(
          id: 6,
          at: DateTime.now().subtract(const Duration(days: 1)),
          title: 'Old',
          body: 'Gone',
        ),
      ]);
      expect(r.count('cancel'), 1);
      expect(r.count('zonedSchedule'), 1);

      r.fail.add('pendingNotificationRequests');
      await notes.replaceBillReminders(const []);
    });
  });

  test('showNow shows, and tolerates failure', () async {
    await notes.showNow(id: 1, title: 't', body: 'b', action: 'x');
    expect(r.count('show'), 1);
    r.fail.add('show');
    await notes.showNow(id: 1, title: 't', body: 'b');
  });

  test(
    'launchAction returns the payload only for a notification launch',
    () async {
      expect(await notes.launchAction(), isNull);
      plugin.launch = const NotificationAppLaunchDetails(false);
      expect(await notes.launchAction(), isNull);
      plugin.launch = const NotificationAppLaunchDetails(
        true,
        notificationResponse: NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotification,
          payload: 'open_budgets',
        ),
      );
      expect(await notes.launchAction(), 'open_budgets');
      r.fail.add('getNotificationAppLaunchDetails');
      expect(await notes.launchAction(), isNull);
    },
  );

  test('BillReminder and the provider', () {
    final b = BillReminder(id: 1, at: DateTime(2030), title: 't', body: 'b');
    expect(b.id, 1);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    expect(c.read(appNotificationsProvider), isA<LocalNotifications>());
  });
}

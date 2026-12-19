import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:accounts_note/core/constants/app_constants.dart';
import 'package:accounts_note/core/services/notifications.dart';
import 'package:accounts_note/core/sync/sync_manager.dart';
import 'package:accounts_note/core/theme/app_theme.dart';
import 'package:accounts_note/data/local/daily_usage_store.dart';
import 'package:accounts_note/data/local/sync_status.dart';
import 'package:accounts_note/data/local/transaction_local_store.dart';
import 'package:accounts_note/data/repositories/account_repository.dart';
import 'package:accounts_note/data/repositories/budget_repository.dart';
import 'package:accounts_note/data/repositories/category_repository.dart';
import 'package:accounts_note/data/repositories/credit_card_repository.dart';
import 'package:accounts_note/data/repositories/offline_transaction_repository.dart';
import 'package:accounts_note/data/repositories/profile_repository.dart';
import 'package:accounts_note/data/repositories/transaction_repository.dart';
import 'package:accounts_note/models/transaction_model.dart';
import 'package:accounts_note/providers/account_provider.dart';
import 'package:accounts_note/providers/auth_provider.dart';
import 'package:accounts_note/providers/budget_provider.dart';
import 'package:accounts_note/providers/category_provider.dart';
import 'package:accounts_note/providers/credit_card_provider.dart';
import 'package:accounts_note/providers/profile_provider.dart';
import 'package:accounts_note/providers/settings_provider.dart';
import 'package:accounts_note/providers/sync_provider.dart';
import 'package:accounts_note/providers/transaction_provider.dart';

export 'package:flutter_riverpod/misc.dart' show Override;

import 'fake_notifications.dart';
import 'fixtures.dart';

/// A ledger held in memory that behaves like the Hive one: writes show up on
/// the next [watch] emission, and tombstoned records stay hidden.
class MemoryLedger extends TransactionLocalStore {
  MemoryLedger([Iterable<TransactionModel> items = const []])
    : _items = {for (final t in items) t.id: t};

  final Map<String, TransactionModel> _items;
  final _changes = StreamController<void>.broadcast();

  List<TransactionModel> _sorted({bool deleted = false}) {
    final list = _items.values.where((t) => deleted || !t.isDeleted).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    return list;
  }

  @override
  String? get uid => testUid;

  @override
  bool get isOpen => true;

  @override
  Future<void> open(String uid) async {}

  @override
  Future<void> close() async {}

  @override
  Future<void> clear() async {
    _items.clear();
    _changes.add(null);
  }

  @override
  List<TransactionModel> getAll() => _sorted();

  @override
  TransactionModel? getById(String id) => _items[id];

  @override
  List<TransactionModel> pending() {
    final items = _sorted(
      deleted: true,
    ).where((t) => t.pendingOp != PendingOp.none).toList();
    items.sort((a, b) => a.updatedAt.compareTo(b.updatedAt));
    return items;
  }

  @override
  Stream<List<TransactionModel>> watch() async* {
    yield getAll();
    await for (final _ in _changes.stream) {
      yield getAll();
    }
  }

  @override
  Future<void> put(TransactionModel tx) async {
    _items[tx.id] = tx;
    _changes.add(null);
  }

  @override
  Future<void> putAll(Iterable<TransactionModel> items) async {
    for (final t in items) {
      _items[t.id] = t;
    }
    _changes.add(null);
  }

  @override
  Future<void> remove(String id) async {
    _items.remove(id);
    _changes.add(null);
  }

  @override
  Future<void> removeAll(Iterable<String> ids) async {
    ids.forEach(_items.remove);
    _changes.add(null);
  }

  @override
  Future<void> reconcileFromCloud(List<TransactionModel> remote) async {
    for (final t in remote) {
      _items.putIfAbsent(t.id, () => t);
    }
    _changes.add(null);
  }
}

/// A connection that is on (or off) as the test says.
class FakeConnectivity implements Connectivity {
  FakeConnectivity({this.online = true});
  bool online;
  final changes = StreamController<List<ConnectivityResult>>.broadcast();

  List<ConnectivityResult> get _now => [
    online ? ConnectivityResult.wifi : ConnectivityResult.none,
  ];

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async => _now;

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged => changes.stream;

  /// Flips the connection and tells listeners.
  void set(bool on) {
    online = on;
    changes.add(_now);
  }
}

/// [extra] replaces any default override for the same provider, so a test
/// can swap one repository without Riverpod objecting to a double override.
List<Override> _merge(List<Override> base, List<Override> extra) {
  final replaced = {for (final o in extra) o.origin};
  return [...base.where((o) => !replaced.contains(o.origin)), ...extra];
}

/// A signed-in Firebase user, for screens that greet by name.
class FakeAuthUser extends Fake implements fb.User {
  FakeAuthUser({
    this.email = 'asha@example.com',
    this.displayName,
    this.photoURL,
    this.emailVerified = true,
    this.providers = const ['password'],
  });
  @override
  final String uid = testUid;
  @override
  final String? email;
  @override
  final String? displayName;
  @override
  final String? photoURL;
  @override
  final bool emailVerified;
  final List<String> providers;
  @override
  List<fb.UserInfo> get providerData => [
    for (final p in providers) _Info(p, email),
  ];
}

class _Info extends Fake implements fb.UserInfo {
  _Info(this.providerId, this.email);
  @override
  final String providerId;
  @override
  final String? email;
}

/// Everything a screen test needs: fake cloud, in-memory ledger, preferences.
class AppHarness {
  AppHarness._(
    this.firestore,
    this.ledger,
    this.prefs,
    this.repo,
    this.connectivity,
  );

  final FakeFirebaseFirestore firestore;
  final MemoryLedger ledger;
  final SharedPreferences prefs;
  final OfflineTransactionRepository repo;
  final FakeConnectivity connectivity;
  final FakeNotifications notifications = FakeNotifications();

  static Future<AppHarness> create({
    Iterable<TransactionModel> ledger = const [],
    Map<String, Object> prefs = const {},
    FakeFirebaseFirestore? firestore,
    bool online = true,
  }) async {
    SharedPreferences.setMockInitialValues(prefs);
    final sp = await SharedPreferences.getInstance();
    final fs = firestore ?? FakeFirebaseFirestore();
    final store = MemoryLedger(ledger);
    final net = FakeConnectivity(online: online);
    final remote = TransactionRepository(firestore: fs);
    final repo = OfflineTransactionRepository(
      store: store,
      remote: remote,
      syncManager: SyncManager(
        store: store,
        repository: remote,
        connectivity: net,
      ),
      autoSync: false,
      usageStore: DailyUsageStore(sp),
    );
    return AppHarness._(fs, store, sp, repo, net);
  }

  Future<void> addDoc(String path, String id, Map<String, dynamic> data) =>
      firestore.collection(path).doc(id).set(data);

  List<Override> overridesFor({
    bool failLedger = false,
    SyncState? sync,
    fb.User? user,
    String? uid = testUid,
  }) => [
    if (user != null)
      authStateProvider.overrideWith((ref) => Stream.value(user)),
    sharedPreferencesProvider.overrideWithValue(prefs),
    deviceCountryProvider.overrideWithValue('IN'),
    currentUidProvider.overrideWithValue(uid),
    localStoreReadyProvider.overrideWith(
      (ref) => failLedger ? throw StateError('no box') : true,
    ),
    transactionLocalStoreProvider.overrideWithValue(ledger),
    offlineTransactionRepositoryProvider.overrideWithValue(repo),
    syncManagerProvider.overrideWithValue(repo.syncManager),
    dailyUsageStoreProvider.overrideWithValue(repo.usageStore!),
    currentSyncStateProvider.overrideWithValue(
      sync ?? const SyncState(firstSyncDone: true),
    ),
    categoryRepositoryProvider.overrideWithValue(
      CategoryRepository(firestore: firestore),
    ),
    creditCardRepositoryProvider.overrideWithValue(
      CreditCardRepository(firestore: firestore),
    ),
    accountRepositoryProvider.overrideWithValue(
      AccountRepository(firestore: firestore),
    ),
    profileRepositoryProvider.overrideWithValue(
      ProfileRepository(firestore: firestore),
    ),
    transactionRepositoryProvider.overrideWithValue(
      TransactionRepository(firestore: firestore),
    ),
    appNotificationsProvider.overrideWithValue(notifications),
    budgetRepositoryProvider.overrideWithValue(
      BudgetRepository(firestore: firestore),
    ),
  ];

  /// Pumps [home] inside the app's providers and theme, on a tall phone.
  Future<ProviderContainer> pump(
    WidgetTester tester,
    Widget home, {
    List<Override> extra = const [],
    Size size = const Size(430, 1400),
    NavigatorObserver? observer,
    bool failLedger = false,
    SyncState? sync,
    fb.User? user,
    ThemeData? theme,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: _merge(
          overridesFor(failLedger: failLedger, sync: sync, user: user),
          extra,
        ),
        child: MaterialApp(
          theme: theme ?? AppTheme.light(),
          navigatorObservers: [?observer],
          home: home,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    return ProviderScope.containerOf(
      tester.element(find.byType(Scaffold).first),
    );
  }
}

extension RoutedPump on AppHarness {
  /// Like [pump], but inside a router that knows every path the app pushes.
  /// Each stub page shows its own path, so a test can assert where a tap
  /// went with `find.text('/accounts')`.
  Future<ProviderContainer> pumpRouted(
    WidgetTester tester,
    Widget home, {
    List<Override> extra = const [],
    Size size = const Size(430, 1400),
    bool failLedger = false,
    SyncState? sync,
    fb.User? user,
    ThemeData? theme,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    const paths = [
      '/accounts',
      '/budgets',
      '/categories',
      '/credit-cards',
      '/dashboard',
      '/feedback',
      '/invite',
      '/login',
      '/recurring',
      '/settings',
      '/subscription',
      '/transaction/add',
      '/transaction/edit',
      '/transactions',
      '/reports',
      '/verify-email',
      '/onboarding',
    ];
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => home),
        for (final p in paths)
          GoRoute(
            path: p,
            builder: (_, _) => Scaffold(body: Center(child: Text(p))),
          ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: _merge(
          overridesFor(failLedger: failLedger, sync: sync, user: user),
          extra,
        ),
        child: MaterialApp.router(
          theme: theme ?? AppTheme.light(),
          routerConfig: router,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    return ProviderScope.containerOf(
      tester.element(find.byType(Scaffold).first),
    );
  }
}

/// Seeds a collection in the harness's fake Firestore.
Future<void> seed(
  AppHarness h,
  String path,
  Map<String, Map<String, dynamic>> docs,
) async {
  for (final e in docs.entries) {
    await h.addDoc(path, e.key, e.value);
  }
}

/// The paths used by the app, for seeding.
String get cardsPath => FirestorePaths.creditCards(testUid);
String get categoriesPath => FirestorePaths.categories(testUid);

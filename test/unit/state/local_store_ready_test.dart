import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager_android/workmanager_android.dart';
import 'package:workmanager_platform_interface/workmanager_platform_interface.dart';
import 'package:accounts_note/core/sync/sync_manager.dart';
import 'package:accounts_note/data/repositories/transaction_repository.dart';
import 'package:accounts_note/providers/auth_provider.dart';
import 'package:accounts_note/providers/settings_provider.dart';
import 'package:accounts_note/providers/sync_provider.dart';
import 'package:accounts_note/providers/transaction_provider.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';

class _Work extends WorkmanagerAndroid {
  final calls = <String>[];
  @override
  Future<void> cancelAll() async => calls.add('cancelAll');
  @override
  Future<void> initialize(Function d, {bool isInDebugMode = false}) async =>
      calls.add('init');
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
  }) async => calls.add('periodic');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Work work;
  late MemoryLedger ledger;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    work = _Work();
    WorkmanagerPlatform.instance = work;
    ledger = MemoryLedger();
  });

  Future<ProviderContainer> make(String? uid) async {
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        currentUidProvider.overrideWithValue(uid),
        transactionLocalStoreProvider.overrideWithValue(ledger),
        transactionRepositoryProvider.overrideWithValue(
          TransactionRepository(firestore: FakeFirebaseFirestore()),
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test(
    'signed out: stops sync, closes the box, cancels background work',
    () async {
      final c = await make(null);
      expect(await c.read(localStoreReadyProvider.future), isFalse);
      expect(work.calls, contains('cancelAll'));
    },
  );

  test('signed in: opens the box and starts syncing', () async {
    final c = await make(testUid);
    expect(await c.read(localStoreReadyProvider.future), isTrue);
    expect(c.read(syncManagerProvider), isA<SyncManager>());
  });
}

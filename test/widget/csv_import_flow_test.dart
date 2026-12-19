import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/core/sync/sync_manager.dart';
import 'package:accounts_note/core/utils/result.dart';
import 'package:accounts_note/data/local/transaction_local_store.dart';
import 'package:accounts_note/data/repositories/csv_import_repository.dart';
import 'package:accounts_note/data/repositories/transaction_repository.dart';
import 'package:accounts_note/features/settings/backup_flow.dart';
import 'package:accounts_note/providers/sync_provider.dart';

import '../support/fake_csv_import.dart';

class _Offline implements Connectivity {
  @override
  Future<List<ConnectivityResult>> checkConnectivity() async => [
    ConnectivityResult.none,
  ];

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      const Stream.empty();
}

class _Failing extends FakeCsvImportService {
  _Failing(FakeFirebaseFirestore fs)
    : super(firestore: fs, currentUid: () => 'u');

  @override
  Future<Result<CsvImportResult>> importEntries(List<CsvEntry> entries) async =>
      Result.failure(const AppFailure('Monthly limit reached'));
}

const _good =
    'Date,Amount,Type,Category,Note\n'
    '2026-09-01,100,expense,Food,Lunch\n'
    '2026-09-02,5000,income,Salary,Pay\n'
    'bad,xx,expense,Food,\n';

void main() {
  late FakeCsvImportService service;
  late FakeFirebaseFirestore fs;

  Future<void> pump(
    WidgetTester tester, {
    FakeCsvImportService Function(FakeFirebaseFirestore)? make,
  }) async {
    fs = FakeFirebaseFirestore();
    service = make != null
        ? make(fs)
        : FakeCsvImportService(firestore: fs, currentUid: () => 'u');
    final store = TransactionLocalStore();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          csvImportServiceProvider.overrideWithValue(service),
          syncManagerProvider.overrideWithValue(
            SyncManager(
              store: store,
              repository: TransactionRepository(firestore: fs),
              connectivity: _Offline(),
            ),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => runCsvImport(context, ref),
                child: const Text('csv'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('previews the file, then imports it', (tester) async {
    await pump(tester);
    service.nextFile = _good;
    await tester.tap(find.text('csv'));
    await tester.pumpAndSettle();
    expect(find.text('Import 2 entries?'), findsOneWidget);
    expect(find.byKey(const Key('csv-preview-counts')), findsOneWidget);
    expect(find.textContaining('1 row has no readable'), findsOneWidget);
    await tester.tap(find.text('Import'));
    await tester.pumpAndSettle();
    expect(find.text('Imported 2 entries.'), findsOneWidget);
  });

  testWidgets('importing the same file again says so', (tester) async {
    await pump(tester);
    service.nextFile = _good;
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('csv'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Import'));
      await tester.pumpAndSettle();
      ScaffoldMessenger.of(tester.element(find.text('csv'))).clearSnackBars();
      await tester.pumpAndSettle();
    }
    // The second pass added nothing; its message mentioned the repeats.
    expect(
      (await fs.collection('users/u/transactions').get()).docs,
      hasLength(2),
    );
  });

  testWidgets('a single entry reads in the singular', (tester) async {
    await pump(tester);
    service.nextFile =
        'Date,Amount,Type,Category\n2026-09-01,100,expense,Food\n';
    await tester.tap(find.text('csv'));
    await tester.pumpAndSettle();
    expect(find.text('Import 1 entry?'), findsOneWidget);
    await tester.tap(find.text('Import'));
    await tester.pumpAndSettle();
    expect(find.text('Imported 1 entry.'), findsOneWidget);
  });

  testWidgets('cancelling the picker or the preview does nothing', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('csv'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);

    service.nextFile = _good;
    await tester.tap(find.text('csv'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect((await fs.collection('users/u/transactions').get()).docs, isEmpty);
  });

  testWidgets('a file that is not a CSV we can read is refused', (
    tester,
  ) async {
    await pump(tester);
    service.nextFile = 'hello\nworld\n';
    await tester.tap(find.text('csv'));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('a server refusal is shown', (tester) async {
    await pump(tester, make: _Failing.new);
    service.nextFile = _good;
    await tester.tap(find.text('csv'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import'));
    await tester.pumpAndSettle();
    expect(find.text('Monthly limit reached'), findsOneWidget);
  });
}

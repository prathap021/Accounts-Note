import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart' as cf;
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_image_compress_platform_interface/flutter_image_compress_platform_interface.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:accounts_note/core/constants/app_constants.dart';
import 'package:accounts_note/core/utils/result.dart';
import 'package:accounts_note/data/repositories/csv_import_repository.dart';
import 'package:accounts_note/data/repositories/receipt_repository.dart';
import 'package:accounts_note/providers/auth_provider.dart';

import '../../support/fake_functions.dart';
import '../../support/fixtures.dart';

class _Compress extends FlutterImageCompressPlatform
    with MockPlatformInterfaceMixin {
  _Compress(this.out);
  final Uint8List Function() out;

  @override
  Future<Uint8List> compressWithList(
    Uint8List image, {
    int minWidth = 1920,
    int minHeight = 1080,
    int quality = 95,
    int rotate = 0,
    int inSampleSize = 1,
    bool autoCorrectionAngle = true,
    CompressFormat format = CompressFormat.jpeg,
    bool keepExif = false,
    int numberOfRetries = 5,
  }) async => out();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Picker extends ImagePickerPlatform with MockPlatformInterfaceMixin {
  XFile? next;
  ImageSource? source;

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    this.source = source;
    return next;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ReceiptRepository', () {
    late FakeFirebaseFirestore fs;
    late ReceiptRepository repo;
    setUp(() {
      fs = FakeFirebaseFirestore();
      repo = ReceiptRepository(firestore: fs);
    });

    test('saves, loads and deletes a photo', () async {
      expect(await repo.load(testUid, 't1'), isNull);
      await repo.save(testUid, 't1', Uint8List.fromList([1, 2, 3]));
      expect(await repo.load(testUid, 't1'), [1, 2, 3]);
      await repo.delete(testUid, 't1');
      expect(await repo.load(testUid, 't1'), isNull);
    });

    test('a document without an image loads as nothing', () async {
      await fs.doc('${FirestorePaths.user(testUid)}/receipts/t2').set({'x': 1});
      expect(await repo.load(testUid, 't2'), isNull);
    });

    test('the image provider needs a signed-in user', () async {
      final signedOut = ProviderContainer(
        overrides: [
          currentUidProvider.overrideWithValue(null),
          receiptRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(signedOut.dispose);
      expect(await signedOut.read(receiptImageProvider('t1').future), isNull);

      await repo.save(testUid, 't1', Uint8List.fromList([9]));
      final c = ProviderContainer(
        overrides: [
          currentUidProvider.overrideWithValue(testUid),
          receiptRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(c.dispose);
      expect(await c.read(receiptImageProvider('t1').future), [9]);
    });

    test('the default providers build', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(c.read(receiptPickerProvider), isA<DeviceReceiptPicker>());
      expect(ReceiptTooLarge().toString(), 'ReceiptTooLarge');
    });
  });

  group('DeviceReceiptPicker', () {
    late _Picker platform;
    var size = 1000;

    setUp(() {
      platform = _Picker();
      ImagePickerPlatform.instance = platform;
      size = 1000;
      FlutterImageCompressPlatform.instance = _Compress(() => Uint8List(size));
    });

    test('backing out gives nothing', () async {
      expect(
        await const DeviceReceiptPicker().pick(ReceiptSource.camera),
        isNull,
      );
      expect(platform.source, ImageSource.camera);
    });

    test('a picked photo is compressed', () async {
      platform.next = XFile.fromData(Uint8List(5000), name: 'p.jpg');
      final out = await const DeviceReceiptPicker().pick(ReceiptSource.gallery);
      expect(out, hasLength(1000));
      expect(platform.source, ImageSource.gallery);
    });

    test('a photo that cannot shrink enough is refused', () async {
      size = ReceiptRepository.maxBytes + 1;
      platform.next = XFile.fromData(Uint8List(5000), name: 'p.jpg');
      expect(
        () => const DeviceReceiptPicker().pick(ReceiptSource.gallery),
        throwsA(isA<ReceiptTooLarge>()),
      );
    });
  });

  group('CsvEntry and the cloud import', () {
    test('an entry serialises for the server', () {
      final e = CsvEntry(
        type: TransactionType.income,
        amount: 5,
        date: DateTime(2026, 1, 2),
        category: 'Pay',
        note: 'n',
        paymentMethod: 'Cash',
        account: 'Wallet',
      );
      expect(e.toMap()['type'], 'income');
      expect(e.toMap()['account'], 'Wallet');
    });

    test('a preview reports its range and split', () {
      final a = CsvEntry(
        type: TransactionType.income,
        amount: 1,
        date: DateTime(2026, 1, 5),
        category: 'x',
      );
      final b = CsvEntry(
        type: TransactionType.expense,
        amount: 1,
        date: DateTime(2026, 1, 2),
        category: 'x',
      );
      final p = CsvPreview(entries: [a, b], skipped: 1);
      expect(p.income, 1);
      expect(p.expense, 1);
      expect(p.first, DateTime(2026, 1, 2));
      expect(p.last, DateTime(2026, 1, 5));
      const empty = CsvPreview(entries: [], skipped: 0);
      expect(empty.first, isNull);
      expect(empty.last, isNull);
      expect(const CsvFormatException('bad').toString(), 'bad');
    });

    final entry = CsvEntry(
      type: TransactionType.expense,
      amount: 1,
      date: DateTime(2026, 1, 2),
      category: 'x',
    );

    test('import returns the server counts', () async {
      final fn = FakeFunctions(
        response: {
          'added': 2,
          'alreadyThere': 1,
          'categoriesAdded': 3,
          'remainingThisMonth': 40,
        },
      );
      final r = await CloudCsvImportService(
        functions: fn,
      ).importEntries([entry]);
      final res = r.when(success: (d) => d, failure: (f) => throw f);
      expect(res.added, 2);
      expect(res.alreadyThere, 1);
      expect(res.categoriesAdded, 3);
      expect(res.remainingThisMonth, 40);
      expect(CsvImportResult.fromMap({}).added, 0);
    });

    test('failures are reported', () async {
      String? message(Result<CsvImportResult> r) =>
          r.when(success: (_) => null, failure: (f) => f.message);
      final server = CloudCsvImportService(
        functions: FakeFunctions(
          error: cf.FirebaseFunctionsException(
            code: 'resource-exhausted',
            message: 'Limit reached',
          ),
        ),
      );
      expect(message(await server.importEntries([entry])), 'Limit reached');
      final other = CloudCsvImportService(
        functions: FakeFunctions(error: Exception('x')),
      );
      expect(message(await other.importEntries([entry])), isNotNull);
    });
  });
}

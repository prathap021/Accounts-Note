import 'dart:convert';
import 'dart:io';

import 'package:cloud_functions/cloud_functions.dart' as cf;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:accounts_note/core/utils/result.dart';
import 'package:accounts_note/data/repositories/backup_repository.dart';
import 'package:accounts_note/data/repositories/referral_repository.dart';

import '../../support/fake_functions.dart';

AppFailure _failure<T>(Result<T> r) => r.when(
  success: (_) => throw StateError('expected failure'),
  failure: (f) => f,
);

T _data<T>(Result<T> r) =>
    r.when(success: (d) => d, failure: (f) => throw StateError(f.message));

String _backupFile({String format = 'accounts-note-backup', Object? payload}) {
  final body =
      payload ??
      {
        'sourceEmail': 'a@b.co',
        'exportedAt': '2026-09-01T10:00:00.000Z',
        'currency': 'INR',
        'collections': {
          'transactions': [
            {
              'data': {
                'date': {'__ts': DateTime(2026, 8, 1).millisecondsSinceEpoch},
              },
            },
            {
              'data': {
                'date': {'__ts': DateTime(2026, 9, 2).millisecondsSinceEpoch},
              },
            },
            {
              'data': {
                'date': {'__ts': DateTime(2026, 8, 15).millisecondsSinceEpoch},
              },
            },
            {
              'data': {'date': 'text'},
            },
          ],
          'categories': [{}],
        },
      };
  return jsonEncode({
    'format': format,
    'data': base64Encode(utf8.encode(jsonEncode(body))),
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('ReferralRepository', () {
    test('reads the member\'s code and progress', () async {
      final fn = FakeFunctions(
        response: {
          'code': 'ABC123',
          'rewards': 1,
          'referrals': 9,
          'paid': 8,
          'perReward': 7,
          'max': 3,
          'days': 365,
          'owed': 1,
          'redeemed': true,
        },
      );
      final info = _data(await ReferralRepository(functions: fn).myCode());
      expect(info.code, 'ABC123');
      expect(info.paid, 8);
      expect(info.towardNext, 1);
      expect(info.redeemed, isTrue);
      expect(info.owed, 1);
    });

    test('missing numbers take their defaults', () async {
      final fn = FakeFunctions(response: {'code': 'X'});
      final info = _data(await ReferralRepository(functions: fn).myCode());
      expect(info.perReward, 7);
      expect(info.max, 3);
      expect(info.days, 365);
      expect(info.redeemed, isFalse);
      const zero = ReferralInfo(
        code: 'x',
        rewards: 0,
        referrals: 0,
        paid: 5,
        perReward: 0,
        max: 3,
        days: 365,
        owed: 0,
        redeemed: false,
      );
      expect(zero.towardNext, 0);
    });

    test('redeeming sends the code', () async {
      final fn = FakeFunctions(response: <Object?, Object?>{});
      expect(
        (await ReferralRepository(functions: fn).redeem('ZZ')).isSuccess,
        isTrue,
      );
      expect(fn.calls['redeemReferral'], {'code': 'ZZ'});
    });

    test('server messages are shown only for the sayable codes', () async {
      for (final code in [
        'invalid-argument',
        'failed-precondition',
        'already-exists',
        'resource-exhausted',
      ]) {
        final fn = FakeFunctions(
          error: cf.FirebaseFunctionsException(
            code: code,
            message: ' Own code ',
          ),
        );
        final f = _failure(await ReferralRepository(functions: fn).redeem('a'));
        expect(f.message, 'Own code');
        expect(f.code, code);
      }
      ReferralRepository repoFor(Object e) =>
          ReferralRepository(functions: FakeFunctions(error: e));
      const generic =
          'Could not reach the server. Check your connection and try again.';
      expect(
        _failure(
          await repoFor(
            cf.FirebaseFunctionsException(
              code: 'not-found',
              message: 'No one has that code',
            ),
          ).redeem('a'),
        ).message,
        'No one has that code',
      );
      expect(
        _failure(
          await repoFor(
            cf.FirebaseFunctionsException(
              code: 'not-found',
              message: 'function missing',
            ),
          ).redeem('a'),
        ).message,
        generic,
      );
      expect(
        _failure(
          await repoFor(
            cf.FirebaseFunctionsException(
              code: 'invalid-argument',
              message: '',
            ),
          ).redeem('a'),
        ).message,
        generic,
      );
      expect(
        _failure(
          await repoFor(
            cf.FirebaseFunctionsException(code: 'not-found', message: ''),
          ).myCode(),
        ).message,
        generic,
      );
      expect(
        _failure(await repoFor(Exception('x')).myCode()).message,
        isNotEmpty,
      );
      expect(
        _failure(await repoFor(Exception('x')).redeem('a')).message,
        isNotEmpty,
      );
    });
  });

  group('BackupRepository', () {
    test('create returns the signed file', () async {
      final fn = FakeFunctions(response: {'content': 'FILE'});
      final r = await BackupRepository(functions: fn).create(currency: 'INR');
      expect(_data(r), 'FILE');
      expect(fn.calls['createBackup'], {'currency': 'INR'});
    });

    test('import returns what changed', () async {
      final fn = FakeFunctions(
        response: {
          'transactionsAdded': 3,
          'transactionsAlreadyThere': 1,
          'categoriesAdded': 2,
          'creditCardsAdded': 1,
          'budgetsImported': 4,
        },
      );
      final s = _data(await BackupRepository(functions: fn).importContent('c'));
      expect(s.transactionsAdded, 3);
      expect(s.transactionsAlreadyThere, 1);
      expect(s.categoriesAdded, 2);
      expect(s.creditCardsAdded, 1);
      expect(s.budgetsImported, 4);
      expect(ImportSummary.fromMap({}).transactionsAdded, 0);
    });

    test('server failures become readable messages', () async {
      Future<void> check(Object error, String expected, {String? code}) async {
        final repo = BackupRepository(functions: FakeFunctions(error: error));
        for (final f in [
          _failure(await repo.create(currency: 'INR')),
          _failure(await repo.importContent('c')),
        ]) {
          expect(f.message, expected);
          if (code != null) expect(f.code, code);
        }
      }

      await check(
        cf.FirebaseFunctionsException(code: 'data-loss', message: 'Tampered'),
        'Tampered',
        code: 'data-loss',
      );
      await check(
        cf.FirebaseFunctionsException(code: 'internal', message: 'stack'),
        'Something went wrong with the backup. Please try again.',
      );
      await check(
        cf.FirebaseFunctionsException(code: 'unknown', message: ''),
        'Something went wrong with the backup. Please try again.',
      );
      await check(
        Exception('offline'),
        'Could not reach the server. Check your connection and try again.',
        code: 'unavailable',
      );
    });

    test('file names carry the date', () {
      expect(
        BackupRepository.fileName(DateTime(2026, 11, 7)),
        'accounts_note_backup_2026-11-07.json',
      );
      expect(BackupRepository.fileName(), startsWith('accounts_note_backup_'));
    });
  });

  group('BackupPreview.parse', () {
    test('describes a backup file', () {
      final p = BackupPreview.parse(_backupFile());
      expect(p.sourceEmail, 'a@b.co');
      expect(p.currency, 'INR');
      expect(p.transactions, 4);
      expect(p.categories, 1);
      expect(p.creditCards, 0);
      expect(p.budgets, 0);
      expect(p.firstDate, DateTime(2026, 8, 1));
      expect(p.lastDate, DateTime(2026, 9, 2));
    });

    test('anything else is not a backup', () {
      for (final bad in [
        'not json',
        _backupFile(format: 'other'),
        jsonEncode({'format': 'accounts-note-backup', 'data': 5}),
        jsonEncode({'format': 'accounts-note-backup', 'data': 'AAAA'}),
        _backupFile(payload: {'exportedAt': 'x', 'collections': {}}),
        '[]',
      ]) {
        expect(
          () => BackupPreview.parse(bad),
          throwsA(isA<FormatException>()),
          reason: bad,
        );
      }
    });
  });

  group('DeviceBackupFiles', () {
    test(
      'writes the file to a temp folder and opens the share sheet',
      () async {
        final dir = Directory.systemTemp.createTempSync('backup_test');
        addTearDown(() => dir.deleteSync(recursive: true));
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final calls = <String>[];
        messenger.setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => dir.path,
        );
        messenger.setMockMethodCallHandler(
          const MethodChannel('dev.fluttercommunity.plus/share'),
          (call) async {
            calls.add(call.method);
            return 'dev.fluttercommunity.plus/share/success';
          },
        );
        addTearDown(() {
          messenger.setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            null,
          );
          messenger.setMockMethodCallHandler(
            const MethodChannel('dev.fluttercommunity.plus/share'),
            null,
          );
        });

        await const DeviceBackupFiles().share('b.json', '{"a":1}');
        expect(File('${dir.path}/b.json').readAsStringSync(), '{"a":1}');
        expect(calls, isNotEmpty);
      },
    );

    test('the providers hand out the real implementations', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(c.read(backupFilesProvider), isA<DeviceBackupFiles>());
    });
  });
}

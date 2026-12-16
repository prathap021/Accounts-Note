import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:accounts_note/core/services/app_review_service.dart';
import 'package:accounts_note/core/services/app_update_service.dart';

/// The thin wrappers over the Play Core and store-review plugins, driven
/// through their platform channels.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  group('PlayUpdateClient', () {
    const channel = MethodChannel('de.ffuf.in_app_update/methods');
    final calls = <String>[];

    setUp(() {
      calls.clear();
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'checkForUpdate') {
          return {
            'updateAvailability': UpdateAvailability.updateAvailable.value,
            'immediateAllowed': true,
            'immediateAllowedPreconditions': [1],
            'flexibleAllowed': true,
            'flexibleAllowedPreconditions': [2],
            'availableVersionCode': 42,
            'installStatus': InstallStatus.unknown.value,
            'packageName': 'com.accountsnote.app',
            'clientVersionStalenessDays': 3,
            'updatePriority': 1,
          };
        }
        return null;
      });
    });
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('every call reaches the plugin', () async {
      const client = PlayUpdateClient();
      final info = await client.checkForUpdate();
      expect(info.availableVersionCode, 42);
      expect(await client.performImmediateUpdate(), AppUpdateResult.success);
      expect(await client.startFlexibleUpdate(), AppUpdateResult.success);
      await client.completeFlexibleUpdate();
      expect(client.installStatus, isA<Stream<InstallStatus>>());
      expect(calls, [
        'checkForUpdate',
        'performImmediateUpdate',
        'startFlexibleUpdate',
        'completeFlexibleUpdate',
      ]);
    });
  });

  group('InAppStoreReview', () {
    const channel = MethodChannel('dev.britannio.in_app_review');
    final calls = <String>[];

    setUp(() {
      calls.clear();
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return call.method == 'isAvailable' ? true : null;
      });
    });
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('availability, review and listing go to the plugin', () async {
      const review = InAppStoreReview();
      expect(await review.isAvailable(), isTrue);
      await review.requestReview();
      // The store listing is only wired for Android, iOS and macOS.
      await expectLater(review.openStoreListing(), throwsUnsupportedError);
      expect(calls, containsAll(['isAvailable', 'requestReview']));
    });
  });
}

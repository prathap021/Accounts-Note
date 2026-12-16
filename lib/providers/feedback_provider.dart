import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../core/utils/result.dart';
import '../data/repositories/feedback_repository.dart';
import 'auth_provider.dart';

final feedbackRepositoryProvider = Provider<FeedbackRepository>((ref) {
  return FeedbackRepository();
});

typedef FeedbackSender =
    Future<Result<bool>> Function({
      required FeedbackType type,
      required String message,
      required bool includeEmail,
    });

/// Sends the message, with the app version and platform so a problem can be
/// reproduced. `includeEmail` lets the developer reply.
final feedbackSenderProvider = Provider<FeedbackSender>((ref) {
  return ({
    required FeedbackType type,
    required String message,
    required bool includeEmail,
  }) async {
    final uid = ref.read(currentUidProvider);
    if (uid == null) {
      return Result.failure(
        const AppFailure('Sign in again to send feedback.'),
      );
    }
    String version;
    try {
      final info = await PackageInfo.fromPlatform();
      version = '${info.version}+${info.buildNumber}';
    } catch (_) {
      version = 'unknown';
    }
    final email = includeEmail
        ? ref.read(authStateProvider).asData?.value?.email
        : null;
    return ref
        .read(feedbackRepositoryProvider)
        .send(
          uid: uid,
          type: type,
          message: message,
          appVersion: version,
          platform: Platform.isIOS ? 'ios' : 'android',
          email: email,
        );
  };
});

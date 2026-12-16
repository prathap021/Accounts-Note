import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/utils/app_log.dart';
import '../../core/utils/result.dart';

enum FeedbackType {
  bug('Problem'),
  idea('Idea'),
  other('Other');

  const FeedbackType(this.label);
  final String label;
}

/// Feedback typed in the app, kept in `feedback/{id}` for the developer.
///
/// The security rules let a signed-in user create one and never read it back.
/// With no connection, Firestore keeps the write and sends it later, so a
/// slow acknowledgement is not treated as a failure.
class FeedbackRepository {
  FeedbackRepository({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  static const minLength = 5;
  static const maxLength = 2000;

  /// How long to wait for the server before saying it is queued.
  static const _ackWait = Duration(seconds: 6);

  /// Returns true when the server confirmed it, false when it was saved on
  /// the phone to be sent when the connection is back.
  Future<Result<bool>> send({
    required String uid,
    required FeedbackType type,
    required String message,
    required String appVersion,
    required String platform,
    String? email,
  }) async {
    final text = message.trim();
    if (text.length < minLength) {
      return Result.failure(
        const AppFailure('Tell us a little more, at least a few words.'),
      );
    }
    try {
      final write = _firestore.collection('feedback').add({
        'uid': uid,
        'type': type.name,
        'message': text.length > maxLength ? text.substring(0, maxLength) : text,
        if (email != null && email.isNotEmpty) 'email': email,
        'appVersion': appVersion,
        'platform': platform,
        'createdAt': FieldValue.serverTimestamp(),
      });
      var confirmed = true;
      await write.timeout(
        _ackWait,
        onTimeout: () {
          confirmed = false;
          appLog('Feedback queued: no server acknowledgement yet');
          return Future<DocumentReference<Map<String, dynamic>>>.value(
            _firestore.collection('feedback').doc(),
          );
        },
      );
      return Result.success(confirmed);
    } on FirebaseException catch (e) {
      appLog('Feedback failed: ${e.code}');
      return Result.failure(
        const AppFailure('Could not send your feedback. Please try again.'),
      );
    } catch (e) {
      return Result.failure(AppFailure.fromException(e));
    }
  }
}

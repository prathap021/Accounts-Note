import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/data/repositories/feedback_repository.dart';

void main() {
  late FakeFirebaseFirestore firestore;
  late FeedbackRepository repo;

  setUp(() {
    firestore = FakeFirebaseFirestore();
    repo = FeedbackRepository(firestore: firestore);
  });

  test('stores the message with who sent it and from which build', () async {
    final result = await repo.send(
      uid: 'asha',
      type: FeedbackType.bug,
      message: '  The report export is blank  ',
      appVersion: '1.0.0+13',
      platform: 'android',
      email: 'asha@example.com',
    );

    expect(result.isSuccess, isTrue);
    final docs = (await firestore.collection('feedback').get()).docs;
    expect(docs, hasLength(1));
    final data = docs.single.data();
    expect(data['uid'], 'asha');
    expect(data['type'], 'bug');
    expect(data['message'], 'The report export is blank');
    expect(data['appVersion'], '1.0.0+13');
    expect(data['platform'], 'android');
    expect(data['email'], 'asha@example.com');
    expect(data.containsKey('createdAt'), isTrue);
  });

  test('leaves the email out when the user did not share it', () async {
    await repo.send(
      uid: 'asha',
      type: FeedbackType.idea,
      message: 'Add a widget please',
      appVersion: '1.0.0+13',
      platform: 'android',
    );
    final data = (await firestore.collection('feedback').get()).docs.single.data();
    expect(data.containsKey('email'), isFalse);
  });

  test('a message that is too short is refused before anything is sent', () async {
    final result = await repo.send(
      uid: 'asha',
      type: FeedbackType.other,
      message: ' hi ',
      appVersion: '1.0.0+13',
      platform: 'android',
    );
    expect(result.isSuccess, isFalse);
    expect((await firestore.collection('feedback').get()).docs, isEmpty);
  });

  test('a very long message is cut to what the rules accept', () async {
    await repo.send(
      uid: 'asha',
      type: FeedbackType.other,
      message: 'x' * 5000,
      appVersion: '1.0.0+13',
      platform: 'android',
    );
    final data = (await firestore.collection('feedback').get()).docs.single.data();
    expect((data['message'] as String).length, FeedbackRepository.maxLength);
  });
}

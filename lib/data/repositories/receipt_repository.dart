import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/constants/app_constants.dart';
import '../../providers/auth_provider.dart';

/// Where a receipt photo comes from.
enum ReceiptSource { camera, gallery }

/// Takes or picks a receipt photo, already shrunk to a size that fits a
/// Firestore document. Behind an interface so tests need no camera.
abstract class ReceiptPicker {
  /// Null when the user backs out. Throws [ReceiptTooLarge] when the photo
  /// can't be brought under [ReceiptRepository.maxBytes].
  Future<Uint8List?> pick(ReceiptSource source);
}

/// The photo could not be made small enough to store.
class ReceiptTooLarge implements Exception {
  const ReceiptTooLarge();

  @override
  String toString() => 'ReceiptTooLarge';
}

/// Shrinks a photo to a receipt-sized JPEG: about [side] px on the short
/// side, re-encoded at falling quality (and then smaller) until it is under
/// [targetBytes]. Done natively, off the UI thread.
///
/// Camera photos are 3–8 MB and screenshots often PNG; both come out around
/// 150–350 KB, still sharp enough to read a printed receipt.
@visibleForTesting
Future<Uint8List?> compressReceipt(
  Uint8List original, {
  int targetBytes = 350 * 1024,
  Future<Uint8List> Function(Uint8List bytes, int side, int quality)? encode,
}) async {
  final run =
      encode ??
      (Uint8List bytes, int side, int quality) =>
          FlutterImageCompress.compressWithList(
            bytes,
            minWidth: side,
            minHeight: side,
            quality: quality,
            format: CompressFormat.jpeg,
          );
  Uint8List? best;
  for (final side in const [1280, 1024, 800]) {
    for (final quality in const [80, 65, 50]) {
      final out = await run(original, side, quality);
      if (out.isEmpty) continue;
      if (best == null || out.length < best.length) best = out;
      if (out.length <= targetBytes) return out;
    }
  }
  // Nothing reached the target; the smallest still fits a document.
  return best != null && best.length <= ReceiptRepository.maxBytes
      ? best
      : null;
}

class DeviceReceiptPicker implements ReceiptPicker {
  const DeviceReceiptPicker();

  @override
  Future<Uint8List?> pick(ReceiptSource source) async {
    final file = await ImagePicker().pickImage(
      source: source == ReceiptSource.camera
          ? ImageSource.camera
          : ImageSource.gallery,
      // A first cut so a 50 MP photo isn't held in memory at full size; the
      // real compression is below.
      maxWidth: 2400,
      maxHeight: 2400,
    );
    if (file == null) return null;
    final small = await compressReceipt(await file.readAsBytes());
    if (small == null) throw const ReceiptTooLarge();
    return small;
  }
}

/// Receipt photos, one document per transaction:
/// users/{uid}/receipts/{transactionId} = {image: bytes, contentType,
/// createdAt}. Kept apart from the transaction so lists never download
/// images; a photo is fetched only when it is opened, and Firestore's cache
/// keeps it for offline use.
class ReceiptRepository {
  ReceiptRepository({
    FirebaseFirestore? firestore,
    this.ackTimeout = const Duration(seconds: 4),
  }) : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;
  final Duration ackTimeout;

  /// Mirrors the limit in firestore.rules.
  static const maxBytes = 900 * 1024;

  DocumentReference<Map<String, dynamic>> _doc(String uid, String txId) =>
      _firestore.doc('${FirestorePaths.user(uid)}/receipts/$txId');

  Future<void> _commit(Future<void> write) async {
    try {
      await write.timeout(ackTimeout);
    } on TimeoutException {
      // Queued offline.
    }
  }

  Future<void> save(String uid, String txId, Uint8List bytes) => _commit(
    _doc(uid, txId).set({
      'image': Blob(bytes),
      'contentType': 'image/jpeg',
      'createdAt': Timestamp.now(),
    }),
  );

  Future<Uint8List?> load(String uid, String txId) async {
    final snap = await _doc(uid, txId).get();
    final blob = snap.data()?['image'];
    return blob is Blob ? blob.bytes : null;
  }

  Future<void> delete(String uid, String txId) =>
      _commit(_doc(uid, txId).delete());
}

final receiptPickerProvider = Provider<ReceiptPicker>(
  (ref) => const DeviceReceiptPicker(),
);

final receiptRepositoryProvider = Provider<ReceiptRepository>(
  (ref) => ReceiptRepository(),
);

/// A transaction's receipt photo, fetched when first shown.
final receiptImageProvider = FutureProvider.autoDispose
    .family<Uint8List?, String>((ref, txId) async {
      final uid = ref.watch(currentUidProvider);
      if (uid == null) return null;
      return ref.watch(receiptRepositoryProvider).load(uid, txId);
    });

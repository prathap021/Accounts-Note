import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/data/repositories/receipt_repository.dart';

/// Receipt photos are shrunk before they are stored: quality steps down,
/// then size, until the photo is small enough, and a photo that never gets
/// there is refused rather than silently dropped.
void main() {
  /// A fake encoder whose output shrinks with size and quality.
  Future<Uint8List> Function(Uint8List, int, int) encoder(
    int Function(int side, int quality) sizeOf,
    List<(int, int)> calls,
  ) =>
      (bytes, side, quality) async {
        calls.add((side, quality));
        return Uint8List(sizeOf(side, quality));
      };

  final photo = Uint8List(5 * 1024 * 1024);

  test('the first setting that fits is used', () async {
    final calls = <(int, int)>[];
    final out = await compressReceipt(
      photo,
      targetBytes: 300000,
      encode: encoder((side, q) => side * q * 3, calls),
    );
    // 1280 × 80 × 3 = 307 200 is over; 1280 × 65 × 3 = 249 600 fits.
    expect(calls, [(1280, 80), (1280, 65)]);
    expect(out!.length, 249600);
  });

  test('steps down in size once quality alone is not enough', () async {
    final calls = <(int, int)>[];
    final out = await compressReceipt(
      photo,
      targetBytes: 100 * 1024,
      encode: encoder((side, q) => side * q * 2, calls),
    );
    expect(calls.first, (1280, 80));
    expect(calls.last.$1, lessThan(1280));
    expect(out!.length, lessThanOrEqualTo(100 * 1024));
  });

  test('settles for the smallest result when it still fits a document',
      () async {
    final out = await compressReceipt(
      photo,
      targetBytes: 10,
      encode: encoder((side, q) => 400 * 1024 + side, []),
    );
    expect(out!.length, 400 * 1024 + 800, reason: 'the smallest attempt');
  });

  test('refuses a photo that cannot be made small enough', () async {
    final out = await compressReceipt(
      photo,
      encode: encoder((side, q) => ReceiptRepository.maxBytes + 1, []),
    );
    expect(out, isNull);
  });
}

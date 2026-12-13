import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';

/// Supplies the key the on-device ledger is encrypted with.
abstract class LocalLedgerKey {
  /// The 256-bit AES key, created on first use.
  Future<List<int>> load();
}

/// A random 256-bit key, made once per install and kept in the platform's
/// secure storage: the Android Keystore, or the iOS Keychain.
///
/// The ledger file on disk is unreadable without it, so a copied app-data
/// folder or a device backup does not expose the user's income and expenses.
/// The key never leaves the device and is not synced: everything in the
/// ledger is also in the user's cloud account, so if the key is ever lost
/// (app data cleared, restored onto a new phone) the ledger is simply
/// downloaded again.
class SecureLocalLedgerKey implements LocalLedgerKey {
  SecureLocalLedgerKey([FlutterSecureStorage? storage])
    : _storage =
          storage ??
          const FlutterSecureStorage(
            // Readable once the phone has been unlocked after a restart, so
            // background sync can still open the ledger while it is locked.
            // "This device" keeps it out of iCloud Keychain: the key belongs
            // with the file it unlocks.
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.first_unlock_this_device,
            ),
          );

  final FlutterSecureStorage _storage;

  static const _name = 'local_ledger_key_v1';

  /// The same key for every caller in this isolate, once read.
  static Future<List<int>>? _cached;

  @override
  Future<List<int>> load() => _cached ??= _loadOrCreate().catchError((
    Object e,
  ) {
    // Let the next call try again rather than remember the failure.
    _cached = null;
    throw e;
  });

  Future<List<int>> _loadOrCreate() async {
    final stored = await _storage.read(key: _name);
    if (stored != null) {
      try {
        final key = base64Decode(stored);
        if (key.length == 32) return key;
      } on FormatException {
        // Unusable: replaced below. The old ledger is downloaded again.
      }
    }
    final key = Hive.generateSecureKey();
    await _storage.write(key: _name, value: base64Encode(key));
    return key;
  }
}

import 'dart:async';

import 'package:hive_ce_flutter/hive_flutter.dart';

import '../../core/utils/app_log.dart';
import '../../models/transaction_model.dart';
import 'local_ledger_key.dart';
import 'sync_status.dart';

/// Hive-backed store of the user's transactions — the primary source the UI
/// reads from. Every write lands here first and is visible immediately;
/// [SyncManager] is what later reconciles it with Firestore.
///
/// One box per user id, so signing into a different account cannot surface the
/// previous account's ledger.
///
/// The box is encrypted with AES-256 under a key from [LocalLedgerKey], kept
/// in the Android Keystore or iOS Keychain, so amounts, notes and categories
/// are never stored on the phone in the clear. Builds before encryption kept
/// an unencrypted box; [open] moves it into the encrypted one and deletes it.
class TransactionLocalStore {
  TransactionLocalStore({LocalLedgerKey? key})
    : _key = key ?? SecureLocalLedgerKey();

  final LocalLedgerKey _key;

  /// The encrypted box, one per user.
  static const _boxPrefix = 'ledger_';

  /// The unencrypted box earlier builds kept.
  static const _legacyBoxPrefix = 'transactions_';

  Box<Map>? _box;
  String? _uid;

  /// Every record, decoded and newest first, including tombstones. Built on
  /// first read after a change and shared until the next one, so the many
  /// readers of a change (the list, the dashboard's totals, the sync counts)
  /// decode the box once between them instead of once each.
  List<TransactionModel>? _decoded;

  /// The same, without tombstones: what the screens show.
  List<TransactionModel>? _visible;

  void _invalidate() {
    _decoded = null;
    _visible = null;
  }

  String? get uid => _uid;
  bool get isOpen => _box?.isOpen ?? false;

  static String boxNameFor(String uid) => '$_boxPrefix$uid';

  static String legacyBoxNameFor(String uid) => '$_legacyBoxPrefix$uid';

  /// Opens the box for [uid]. Safe to call repeatedly; re-opens only when the
  /// signed-in user actually changes.
  Future<void> open(String uid) async {
    if (_uid == uid && isOpen) return;
    await close();
    final cipher = HiveAesCipher(await _key.load());
    final box = await _openEncrypted(boxNameFor(uid), cipher);
    await _moveLegacyBox(uid, into: box);
    _box = box;
    _uid = uid;
    _invalidate();
  }

  /// Opens the encrypted box, starting an empty one when the file on disk was
  /// written under a key this phone no longer has (restored onto a new phone,
  /// secure storage reset). Nobody can read that file again, and the ledger is
  /// downloaded from the cloud instead.
  ///
  /// Only that failure replaces the file. Anything else is rethrown, so a
  /// passing problem never costs the user entries still waiting to sync.
  static Future<Box<Map>> _openEncrypted(String name, HiveCipher cipher) async {
    try {
      return await Hive.openBox<Map>(name, encryptionCipher: cipher);
    } on HiveError catch (e) {
      // Hive has no error code for this; ledger_encryption_test pins it.
      if (!e.message.contains('encryption cipher may be wrong')) rethrow;
      appLog('Ledger key no longer matches; starting an empty ledger');
      await Hive.deleteBoxFromDisk(name);
      return Hive.openBox<Map>(name, encryptionCipher: cipher);
    }
  }

  /// Moves an unencrypted box left by an earlier build into the encrypted
  /// one, then deletes it from disk.
  ///
  /// Only records the encrypted box does not have yet are copied, so if this
  /// is interrupted, running it again on the next open finishes the job
  /// without overwriting anything newer.
  static Future<void> _moveLegacyBox(String uid, {required Box<Map> into}) async {
    final legacyName = legacyBoxNameFor(uid);
    if (!await Hive.boxExists(legacyName)) return;
    final legacy = await Hive.openBox<Map>(legacyName);
    final missing = <dynamic, Map>{
      for (final key in legacy.keys)
        if (!into.containsKey(key)) key: legacy.get(key)!,
    };
    if (missing.isNotEmpty) await into.putAll(missing);
    await into.flush();
    await legacy.deleteFromDisk();
  }

  Future<void> close() async {
    await _box?.close();
    _box = null;
    _uid = null;
    _invalidate();
  }

  /// Wipes this user's local ledger — used on sign-out and account deletion so
  /// nothing is left on the device.
  Future<void> clear() async {
    _invalidate();
    await _box?.clear();
    _invalidate();
  }

  List<TransactionModel> _readAll({bool includeDeleted = false}) {
    final box = _box;
    if (box == null || !box.isOpen) return const [];
    final all = _decoded ??= List.unmodifiable(
      box.values.map(TransactionModel.fromLocalMap).toList()
        ..sort((a, b) => b.date.compareTo(a.date)),
    );
    if (includeDeleted) return all;
    return _visible ??= List.unmodifiable(all.where((t) => !t.isDeleted));
  }

  /// Newest first, excluding records tombstoned for deletion.
  List<TransactionModel> getAll() => _readAll();

  TransactionModel? getById(String id) {
    final raw = _box?.get(id);
    return raw == null ? null : TransactionModel.fromLocalMap(raw);
  }

  /// Everything still owing a cloud write, oldest first so the queue drains in
  /// the order the user created it.
  List<TransactionModel> pending() {
    final items = _readAll(includeDeleted: true)
        .where((t) => t.pendingOp != PendingOp.none)
        .toList();
    items.sort((a, b) => a.updatedAt.compareTo(b.updatedAt));
    return items;
  }

  int get pendingCount =>
      pending().where((t) => t.syncStatus != SyncStatus.failed).length;

  int get failedCount =>
      pending().where((t) => t.syncStatus == SyncStatus.failed).length;

  /// Emits the current list immediately, then again after local changes, so
  /// the UI never waits on the network for its first frame.
  ///
  /// Hive reports every record written as a separate event: a cloud pull of
  /// a few hundred entries is a few hundred events. They are gathered into
  /// one emission per burst, so a sync rebuilds the screens once, not once
  /// per record (which is what made pull-to-refresh and the first launch
  /// stutter).
  Stream<List<TransactionModel>> watch() {
    final box = _box;
    if (box == null || !box.isOpen) return Stream.value(getAll());

    StreamSubscription<BoxEvent>? events;
    Timer? flush;
    late final StreamController<List<TransactionModel>> out;
    out = StreamController<List<TransactionModel>>(
      onListen: () {
        out.add(getAll());
        events = box.watch().listen((_) {
          _invalidate();
          flush ??= Timer(Duration.zero, () {
            flush = null;
            if (!out.isClosed && box.isOpen) out.add(getAll());
          });
        });
      },
      onCancel: () async {
        flush?.cancel();
        await events?.cancel();
      },
    );
    return out.stream;
  }

  Future<void> put(TransactionModel tx) async {
    _invalidate();
    await _box?.put(tx.id, tx.toLocalMap());
    _invalidate();
  }

  /// Bulk upsert used by the cloud pull. Writes once so watchers rebuild a
  /// single time rather than once per record.
  Future<void> putAll(Iterable<TransactionModel> items) async {
    final box = _box;
    if (box == null || !box.isOpen) return;
    _invalidate();
    await box.putAll({for (final t in items) t.id: t.toLocalMap()});
    _invalidate();
  }

  Future<void> remove(String id) async {
    _invalidate();
    await _box?.delete(id);
    _invalidate();
  }

  Future<void> removeAll(Iterable<String> ids) async {
    final box = _box;
    if (box == null || !box.isOpen) return;
    _invalidate();
    await box.deleteAll(ids);
    _invalidate();
  }

  /// Same keys, same values. Local maps hold only primitives.
  static bool _sameRecord(Map? stored, Map<String, dynamic> next) {
    if (stored == null || stored.length != next.length) return false;
    for (final e in next.entries) {
      if (stored[e.key] != e.value) return false;
    }
    return true;
  }

  /// Replaces the local set with what the cloud returned, while protecting any
  /// record that still owes a write — those are the user's newest intent and
  /// must not be clobbered by a stale server copy.
  Future<void> reconcileFromCloud(List<TransactionModel> remote) async {
    final box = _box;
    if (box == null || !box.isOpen) return;

    final locallyPending = {
      for (final t in pending()) t.id,
    };

    // Only what actually changed: rewriting identical records would wake
    // every listener for nothing on each sync.
    final toWrite = <String, Map>{};
    for (final t in remote) {
      if (locallyPending.contains(t.id)) continue;
      final next = t.toLocalMap();
      if (_sameRecord(box.get(t.id), next)) continue;
      toWrite[t.id] = next;
    }

    // Anything the cloud no longer has, and that we are not still pushing,
    // was deleted elsewhere — drop it locally too.
    final remoteIds = remote.map((t) => t.id).toSet();
    final stale = _readAll(includeDeleted: true)
        .where((t) =>
            !remoteIds.contains(t.id) && !locallyPending.contains(t.id))
        .map((t) => t.id)
        .toList();

    _invalidate();
    if (toWrite.isNotEmpty) await box.putAll(toWrite);
    if (stale.isNotEmpty) await box.deleteAll(stale);
    _invalidate();
  }
}

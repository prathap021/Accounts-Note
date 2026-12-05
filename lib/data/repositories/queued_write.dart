import 'dart:async';

/// How long a Firestore write waits for the server before trusting the
/// local cache.
const kWriteAckTimeout = Duration(seconds: 4);

/// Waits for a Firestore [write], but never past [timeout].
///
/// Firestore applies a write to its local cache at once (and every listener
/// sees it straight away), but only completes the future when the server
/// acknowledges it — which, offline, is never. Awaiting it directly leaves a
/// form spinning until the network returns. So give the server a moment and
/// otherwise trust the queued write: it is already on screen and syncs in
/// the background on reconnect.
///
/// A rejection that arrives in time (say, a security rule) still surfaces as
/// an error; one that arrives later is absorbed rather than escaping as an
/// uncaught error.
Future<void> commitOrQueue(
  Future<void> write, {
  Duration timeout = kWriteAckTimeout,
}) async {
  try {
    await write.timeout(timeout);
  } on TimeoutException {
    // Queued offline; Firestore sends it when the connection returns.
  }
}

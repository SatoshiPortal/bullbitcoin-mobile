import 'package:primitives/primitives.dart';

import '../sync_failure.dart';

/// Applies the user freezes to the native wallet stores, which keep their own
/// locks outside the labels store.
///
/// A freeze is committed to the labels store first; the native write can then
/// fail, be interrupted or race another writer, so every call must be
/// replayable and idempotent. A failed call is not an empty success: the
/// policy stays frozen and a later reconcile retries the native write.
abstract interface class FreezeMirrorPort {
  /// Locks every frozen outpoint the wallets still hold. Never unlocks.
  Future<Result<void, SyncFailure>> apply(Set<Outpoint> frozen);

  /// Releases the locks this app owns for [outpoints]. Only an explicit
  /// unfreeze calls this, after which the labels store removes the freeze.
  Future<Result<void, SyncFailure>> release(Set<Outpoint> outpoints);
}

import 'package:primitives/primitives.dart';
import 'package:startup/startup.dart';
import 'package:sync/sync.dart';
import 'package:sync/write.dart';

/// Runs [load] with a test-owned step before, after, or instead of it.
typedef AroundLoad = Future<Result<WalletRevision, SyncFailure>> Function(
  Future<Result<WalletRevision, SyncFailure>> Function() load,
);

/// The production open seam of [ForegroundBalanceStartup.mount], with a hook on
/// each startup-driven catalogue-bound load. The handle itself is the real
/// wallet handle: only the timing or the outcome of the local load changes.
Future<Result<ForegroundBalanceHandle, SyncFailure>> openWalletWithLoad(
  WalletNativeRuntime native,
  WalletKey key, {
  AroundLoad? around,
}) async {
  final result = await native.wallet(key);
  switch (result) {
    case Err(:final failure):
      return Err(failure);
    case Ok(:final value):
      return Ok((
        snapshot: () => value.snapshot,
        snapshots: value.snapshots,
        generation: value.generation,
        load: (catalogue) {
          Future<Result<WalletRevision, SyncFailure>> load() =>
              native.loadWalletFromCatalogue(value, catalogue);
          return around == null ? load() : around(load);
        },
      ));
  }
}

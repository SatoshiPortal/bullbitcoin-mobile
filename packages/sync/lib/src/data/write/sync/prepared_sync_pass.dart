import 'package:primitives/primitives.dart';

import '../../../domain/public_wallet_descriptor.dart';
import '../../../domain/sync_failure.dart';
import 'sync_pass.dart';

/// A chain scan prepared under writer admission and fetched without the
/// writer lease. [commit] reopens the authoritative wallet under a new lease.
abstract interface class PreparedSyncPass {
  Future<Result<void, SyncFailure>> fetch();

  /// Whether this pass covered the full wallet (as opposed to targeted or
  /// no-owned-target passes) and may clear `needsSync`.
  bool get coversFullWallet;

  Future<SyncPassOutcome> commit(
    PublicWalletDescriptor descriptor,
    int? issuedReceiveIndex, {
    required void Function() markMutation,
    required void Function(bool) reportChanges,
    Set<String> protectedLocalBroadcasts = const {},
    void Function(Set<String> listedTxids)? reportListedTxids,
    void Function(Set<String> conflictTxids)? reportConflictTxids,
  });

  /// Commit rejected the fetched update as stale without persisting it. Only
  /// the writer can authorize a refetch once it has closed the intent.
  bool get needsRefetch;

  String? get cacheDiagnostics;

  /// Optional best-effort cache maintenance, after the commit lease closed.
  Future<void> finishCache();

  void close();
}

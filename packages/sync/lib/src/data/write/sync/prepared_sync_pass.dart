import 'package:primitives/primitives.dart';

import '../../../domain/public_wallet_descriptor.dart';
import '../../../domain/sync_failure.dart';
import 'sync_pass.dart';

typedef SyncSpendEvidence = ({
  Set<String> observed,
  Map<String, Set<String>> inputs,
  Set<String> settled,
  Set<String> absent,
});

/// A chain scan prepared under writer admission and fetched without the
/// writer lease. [commit] reopens the authoritative wallet under a new lease.
abstract interface class PreparedSyncPass {
  void trackSpendTransactions(Map<String, Set<String>> inputsByTxid);

  Future<Result<void, SyncFailure>> fetch();

  Future<SyncPassOutcome> commit(
    PublicWalletDescriptor descriptor,
    int? issuedReceiveIndex, {
    required void Function() markMutation,
    required void Function(bool) reportChanges,
    required void Function(SyncSpendEvidence) reportSpendEvidence,
  });

  /// Commit rejected the fetched update as stale without persisting it. Only
  /// the writer can authorize a refetch once it has closed the intent.
  bool get needsRefetch;

  String? get cacheDiagnostics;

  /// Optional best-effort cache maintenance, after the commit lease closed.
  Future<void> finishCache();

  void close();
}

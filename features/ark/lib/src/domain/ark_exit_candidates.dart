import 'package:ark/ark.dart';

/// The VTXOs an emergency exit can take. A stale inventory offers them too: an unreachable server is when an exit is needed, and the client proves each one against the chain before it starts. Never one already exiting: it stays spendable until its own exit transaction is broadcast.
Iterable<ArkVtxo> arkExitCandidates(ArkSnapshot snapshot) {
  final tip = snapshot.tipHeight;
  if (tip == null || snapshot.recovery != ArkRecoveryStatus.complete) {
    return const [];
  }
  final exiting = {
    for (final exit in snapshot.exitDetails)
      if (exit.status != ArkExitStatus.none &&
          exit.status != ArkExitStatus.failed &&
          exit.status != ArkExitStatus.canceled)
        exit.id,
  };
  return snapshot.vtxos.where(
    (vtxo) =>
        !exiting.contains(vtxo.id) &&
        vtxo.state == ArkVtxoState.spendable &&
        !vtxo.pendingRound &&
        vtxo.expiryHeight > tip,
  );
}

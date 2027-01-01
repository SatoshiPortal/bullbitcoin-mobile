import 'package:ark/ark.dart';
import 'package:primitives/primitives.dart';

typedef ArkExitGroup = ({ArkExit exit, List<ArkExit> vtxos});

/// The exits as the user started them: VTXOs exited in one go are one exit, read as their least advanced member, with their total amount. One that left its exit, spent before it completed, no longer counts.
List<ArkExitGroup> arkExitGroups(ArkSnapshot snapshot) {
  final starts = [
    for (final op in snapshot.operations)
      if (op.kind == ArkOperationKind.emergencyExit && op.actualIds.isNotEmpty)
        op,
  ];
  final members = <String, List<ArkExit>>{};
  for (final exit in _vtxoExits(snapshot)) {
    final start = starts.where((op) => op.actualIds.contains(exit.id));
    final key = start.isEmpty ? exit.id : start.first.id;
    (members[key] ??= []).add(exit);
  }
  return [
    for (final MapEntry(:key, :value) in members.entries)
      (
        exit: value.length == 1 ? value.single : _combine(key, value),
        vtxos: _remaining(value),
      ),
  ];
}

const _progress = [
  ArkExitStatus.unknown,
  ArkExitStatus.pending,
  ArkExitStatus.claimable,
  ArkExitStatus.submitted,
  ArkExitStatus.claimed,
];

/// Those still exiting or done; all of them when none is left.
List<ArkExit> _remaining(List<ArkExit> exits) {
  final live = exits.where((e) => _progress.contains(e.status)).toList();
  return live.isEmpty ? exits : live;
}

/// One exit of several VTXOs: as far along as its slowest member that can
/// still finish. A member that failed or vanished does not hold it back.
ArkExit _combine(String id, List<ArkExit> all) {
  final exits = _remaining(all);
  final status = !_progress.contains(exits.first.status)
      ? exits.first.status
      : exits
            .map((e) => e.status)
            .reduce(
              (a, b) => _progress.indexOf(a) <= _progress.indexOf(b) ? a : b,
            );
  // VTXOs can share exit transactions: each counts once, as far along as any of them saw it.
  final transactions = <String, ArkExitTransaction>{};
  for (final t in exits.expand((e) => e.transactions)) {
    final seen = transactions[t.txid];
    if (seen == null || t.status.index > seen.status.index) {
      transactions[t.txid] = t;
    }
  }
  final delays = [for (final e in exits) ?e.delayBlocks];
  final heights = [for (final e in exits) e.claimableHeight];
  return ArkExit(
    id: id,
    amount: Sats(exits.fold(BigInt.zero, (sum, e) => sum + e.amount.value)),
    status: status,
    // Claimable when the last of them is; unknown while any is unrolling.
    claimableHeight: heights.isEmpty || heights.contains(null)
        ? null
        : heights.nonNulls.reduce((a, b) => a > b ? a : b),
    claimTxid: exits.map((e) => e.claimTxid).nonNulls.firstOrNull,
    delayBlocks: delays.isEmpty ? null : delays.reduce((a, b) => a > b ? a : b),
    transactions: [...transactions.values],
  );
}

/// Each VTXO's exit as the user should read it. A claimable one whose
/// claim the app already sent is Claiming, before Bark sees it confirm.
List<ArkExit> _vtxoExits(ArkSnapshot snapshot) => [
  for (final exit in snapshot.exitDetails)
    if (exit.status == ArkExitStatus.claimable &&
        snapshot.operations.any(
          (op) =>
              op.kind == ArkOperationKind.claim &&
              (op.status == ArkOperationStatus.admitted ||
                  op.status == ArkOperationStatus.pending ||
                  op.status == ArkOperationStatus.succeeded) &&
              op.actualIds.contains(exit.id),
        ))
      ArkExit(
        id: exit.id,
        amount: exit.amount,
        status: ArkExitStatus.submitted,
        claimableHeight: exit.claimableHeight,
        claimTxid: exit.claimTxid,
        delayBlocks: exit.delayBlocks,
        transactions: exit.transactions,
      )
    else
      exit,
  ..._claimed(snapshot),
];

/// Exits that finished: Bark forgets an exit once it is claimed, but the
/// app keeps each claim it made, so they stay listed as history.
List<ArkExit> _claimed(ArkSnapshot snapshot) {
  final live = {for (final exit in snapshot.exitDetails) exit.id};
  return [
    for (final op in snapshot.operations.reversed)
      if (op.kind == ArkOperationKind.claim &&
          op.status == ArkOperationStatus.succeeded)
        if (op.claimRecovery case final recovery?)
          for (final id in op.actualIds)
            if (!live.contains(id))
              ArkExit(
                id: id,
                amount: switch (snapshot.vtxos.where((v) => v.id == id)) {
                  final found when found.isNotEmpty => found.first.amount,
                  // Only the claim's own total is known for this VTXO.
                  _ when op.actualIds.length == 1 => recovery.net,
                  _ => Sats.zero,
                },
                status: ArkExitStatus.claimed,
                claimTxid: recovery.txid,
              ),
  ];
}

/// The exit in [arkExitGroups] that [movement] of [ArkSnapshot.shownMovements] records; null for anything else, and for an exit that ended without leaving Ark.
String? arkExitOf(ArkMovement movement) {
  if (movement.kind != ArkMovementKind.exit ||
      movement.status == ArkMovementStatus.failed) {
    return null;
  }
  return switch (movement.inputVtxoIds) {
    [final vtxo] => vtxo,
    _ => movement.id,
  };
}

/// Whether [movement] is an exit that ended because its VTXOs were spent in Ark first.
bool arkExitCanceled(ArkSnapshot snapshot, ArkMovement movement) {
  if (movement.kind != ArkMovementKind.exit ||
      movement.status != ArkMovementStatus.failed) {
    return false;
  }
  final ended = snapshot.exitDetails.where(
    (exit) => movement.inputVtxoIds.contains(exit.id),
  );
  return ended.isNotEmpty &&
      ended.every((exit) => exit.status == ArkExitStatus.canceled);
}

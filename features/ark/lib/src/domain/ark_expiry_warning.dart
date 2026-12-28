import 'package:ark/ark.dart';

/// An estimate, not a claim that Bitcoin blocks follow a clock. Safety UI must
/// retain the warning until an authoritative observation replaces the inputs.
final class ArkExpiryWarning {
  final ArkAccountId account;
  final Map<String, int> expiries;

  /// Null when every expiry has a refresh scheduled ahead of it.
  final DateTime? notifyAt;
  final int revision;
  final int tipHeight;
  final Set<String> retiredKeys;
  ArkExpiryWarning._(
    this.account,
    this.expiries,
    this.notifyAt,
    this.revision,
    this.tipHeight,
    this.retiredKeys,
  );

  static ArkExpiryWarning? fromSnapshot(ArkSnapshot snapshot) {
    final tip = snapshot.tipHeight;
    if (tip == null) {
      return null;
    }
    final pendingBoards = snapshot.pendingBoards.map((b) => b.vtxoId).toSet();
    bool admitsBound(ArkVtxo vtxo) =>
        !pendingBoards.contains(vtxo.id) ||
        vtxo.state == ArkVtxoState.spendable;
    final notRetired = snapshot.vtxos
        .where(
          (v) =>
              v.state != ArkVtxoState.spent && v.state != ArkVtxoState.exited,
        )
        .toList();
    // An abandoned Board is not a new expiry obligation, but its presence
    // cannot prove that an earlier obligation was retired by a renewal.
    final liveIds = notRetired.map((v) => v.id).toSet();
    final live = notRetired
        .where((v) => v.state != ArkVtxoState.abandonedBoard)
        .toList();
    final observedReplacementIds = live
        .where(
          (v) =>
              admitsBound(v) &&
              (v.state == ArkVtxoState.spendable ||
                  v.state == ArkVtxoState.locked) &&
              !v.pendingRound,
        )
        .map((v) => v.id)
        .toSet();
    final retiredIds = <String>{};
    // Positive known expiries may tighten alarms even during degraded reads.
    // Retirement needs the stronger complete, fresh observation predicate.
    final mayRetire =
        !snapshot.stale &&
        snapshot.vtxoInventoryComplete &&
        snapshot.recovery == ArkRecoveryStatus.complete &&
        snapshot.renewal != ArkRenewalStatus.delegated;
    for (final movement in snapshot.movements) {
      if (mayRetire &&
          movement.kind == ArkMovementKind.renewal &&
          movement.status == ArkMovementStatus.successful &&
          movement.inputVtxoIds.isNotEmpty &&
          movement.outputVtxoIds.isNotEmpty &&
          movement.inputVtxoIds.every((id) => !liveIds.contains(id)) &&
          movement.outputVtxoIds.every(observedReplacementIds.contains)) {
        retiredIds.addAll(movement.inputVtxoIds);
      }
    }
    // The server refreshes these by itself, a day before they expire.
    final scheduled = {
      for (final v in live)
        if (v.refreshScheduled) v.id,
    };
    if (mayRetire) {
      retiredIds.addAll(scheduled);
      // Spent, exited or paid out: nothing is left to expire.
      retiredIds.addAll([
        for (final v in snapshot.vtxos)
          if (v.state == ArkVtxoState.spent || v.state == ArkVtxoState.exited)
            v.id,
      ]);
    }
    final retired = {for (final id in retiredIds) 'vtxo:$id'};
    final expiries = {
      for (final v in live)
        if (admitsBound(v) && !scheduled.contains(v.id))
          'vtxo:${v.id}': v.expiryHeight,
    };
    if (expiries.isEmpty && retired.isEmpty) return null;
    final notifyAt = expiries.isEmpty
        ? null
        : snapshot.observedAt.add(
            Duration(
              minutes:
                  (expiries.values.reduce((a, b) => a < b ? a : b) - tip) * 10,
              hours: -24,
            ),
          );
    return ArkExpiryWarning._(
      snapshot.account,
      Map.unmodifiable(expiries),
      notifyAt,
      snapshot.revision,
      tip,
      Set.unmodifiable(retired),
    );
  }

  /// Each obligation retains its earliest admitted deadline until a scheduled
  /// refresh, a positive linked replacement or a VTXO seen spent or exited,
  /// never just disappearance from the current inventory.
  Map<String, DateTime> get deadlines {
    final notifyAt = this.notifyAt;
    if (notifyAt == null) return const {};
    final earliest = expiries.values.reduce((a, b) => a < b ? a : b);
    return Map.unmodifiable({
      for (final entry in expiries.entries)
        entry.key: notifyAt.add(
          Duration(minutes: (entry.value - earliest) * 10),
        ),
    });
  }

  bool sameInputs(ArkExpiryWarning other) =>
      expiries.length == other.expiries.length &&
      expiries.entries.every(
        (entry) => other.expiries[entry.key] == entry.value,
      );
}

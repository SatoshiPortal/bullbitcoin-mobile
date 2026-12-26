import 'package:ark/ark.dart';
import 'package:ark_pages/ark_pages.dart';

/// What needs the user: a refresh the server missed, a renewal that is due or failed, co-signers that did not confirm a refresh, funds while Ark is off, or a VTXO that left without a record of where it went. A renewal already under way shows as Pending in the activity list.
ArkAccountAttention? arkAttentionKind({
  required ArkSnapshot snapshot,
  required bool enabled,
}) {
  final live = snapshot.vtxos.where(
    (v) => v.state == ArkVtxoState.spendable || v.state == ArkVtxoState.locked,
  );
  if (snapshot.renewal != ArkRenewalStatus.delegated &&
      live.any((v) => v.refreshMissed)) {
    return ArkAccountAttention.refreshMissed;
  }
  if (snapshot.renewal case ArkRenewalStatus.due || ArkRenewalStatus.failed) {
    return ArkAccountAttention.renewalDue;
  }
  if (live.any((v) => v.cosignersUnconfirmed)) {
    return ArkAccountAttention.cosignersUnconfirmed;
  }
  if (!enabled && snapshot.hasFundsOrObligations) {
    return ArkAccountAttention.offFunded;
  }
  // An out-of-date wallet says so itself, and a Board still waiting on its funding is no loss.
  final boards = snapshot.pendingBoards.map((b) => b.vtxoId).toSet();
  return !snapshot.stale &&
          snapshot.vtxos.any(
            (v) => v.state == ArkVtxoState.unknown && !boards.contains(v.id),
          )
      ? ArkAccountAttention.unaccounted
      : null;
}

/// Ark attention copy for the wallet entry point.
String? arkAttentionMessage({
  required ArkSnapshot snapshot,
  required bool enabled,
  required ArkLocalizations l10n,
}) => switch (arkAttentionKind(snapshot: snapshot, enabled: enabled)) {
  ArkAccountAttention.refreshMissed => l10n.arkRefreshMissed,
  ArkAccountAttention.renewalDue => l10n.renewalWarning,
  ArkAccountAttention.cosignersUnconfirmed => l10n.arkCosignersUnconfirmed,
  ArkAccountAttention.offFunded => l10n.offFunded,
  ArkAccountAttention.unaccounted => l10n.arkUnaccounted,
  null => null,
};

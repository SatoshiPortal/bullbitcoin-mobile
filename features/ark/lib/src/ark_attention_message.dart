import 'package:ark/ark.dart';
import 'package:ark_pages/ark_pages.dart';

/// What needs the user: a refresh the server missed, a renewal that is due or failed, co-signers that did not confirm a refresh, or funds while Ark is off. A renewal already under way shows as Pending in the activity list.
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
  return !enabled && snapshot.hasFundsOrObligations
      ? ArkAccountAttention.offFunded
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
  null => null,
};

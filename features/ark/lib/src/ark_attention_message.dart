import 'package:ark/ark.dart';
import 'package:ark_pages/ark_pages.dart';

/// What needs the user: a renewal that is due or failed, or funds while Ark is
/// off. A renewal already under way shows as Pending in the activity list.
ArkAccountAttention? arkAttentionKind({
  required ArkSnapshot snapshot,
  required bool enabled,
}) => switch (snapshot.renewal) {
  ArkRenewalStatus.due ||
  ArkRenewalStatus.failed => ArkAccountAttention.renewalDue,
  _ =>
    !enabled && snapshot.hasFundsOrObligations
        ? ArkAccountAttention.offFunded
        : null,
};

/// Ark attention copy for the wallet entry point.
String? arkAttentionMessage({
  required ArkSnapshot snapshot,
  required bool enabled,
  required ArkLocalizations l10n,
}) => switch (arkAttentionKind(snapshot: snapshot, enabled: enabled)) {
  ArkAccountAttention.renewalDue => l10n.renewalWarning,
  ArkAccountAttention.offFunded => l10n.offFunded,
  null => null,
};

import 'package:ark/ark.dart';

import '../../generated/l10n/ark_localizations.dart';

/// Ark attention copy: renewal that needs the user, or funds while Ark is off.
/// A renewal already under way shows as Pending in the activity list.
String? arkAttentionMessage({
  required ArkSnapshot snapshot,
  required bool enabled,
  required ArkLocalizations l10n,
}) => switch (snapshot.renewal) {
  ArkRenewalStatus.due || ArkRenewalStatus.failed => l10n.renewalWarning,
  _ => !enabled && snapshot.hasFundsOrObligations ? l10n.offFunded : null,
};

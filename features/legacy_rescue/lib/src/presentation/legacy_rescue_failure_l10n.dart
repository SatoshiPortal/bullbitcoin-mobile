import 'package:flutter/widgets.dart';

import 'package:legacy_rescue/src/domain/legacy_rescue_failure.dart';
import 'package:legacy_rescue/src/l10n.dart';

extension LegacyRescueFailureL10n on LegacyRescueFailure {
  /// The only place a rescue failure reaches user copy.
  ///
  /// The terminal failures never render here: that state has its own fixed copy
  /// and no retry. The catch-all returns a generic localized message, never the
  /// adapter's `logMessage`: the end user never sees a developer detail.
  ///
  /// The reader variants never reach this screen — the adapter maps them at its
  /// own boundary — but they answer the switch all the same, with the same
  /// generic message, so a misuse shows support rather than a developer string.
  String toTranslated(BuildContext context) => switch (this) {
    LegacyRescuePinRejectedFailure() => context.loc.rescuePinWrong,
    LegacyRescuePinLockedFailure(:final remainingSeconds) =>
      context.loc.rescuePinLocked(remainingSeconds),
    LegacyRescuePinUnavailableFailure() => context.loc.rescuePinUnavailable,
    LegacyRescueStoreUnreadableFailure() ||
    LegacyRescueStoreAmbiguousFailure() ||
    LegacyRescueUnexpectedFailure() => context.loc.rescueUnexpectedMessage,
    LegacyStoreUnavailableFailure() ||
    LegacySeedUnreadableFailure() ||
    LegacyPinRejectedFailure() ||
    LegacyPinLockedFailure() ||
    LegacyRescueThrottleUnavailableFailure() ||
    LegacyRescueNotAuthorizedFailure() ||
    LegacyRescueUnavailableFailure() => context.loc.rescueUnexpectedMessage,
  };
}

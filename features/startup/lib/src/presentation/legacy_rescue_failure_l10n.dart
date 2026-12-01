import 'package:startup/src/domain/app_startup_failure.dart';
import 'package:startup/src/l10n.dart';
import 'package:flutter/widgets.dart';

extension LegacyRescueFailureL10n on LegacyRescueFailure {
  /// The only place a rescue failure reaches user copy.
  ///
  /// The terminal failures never render here: that state has its own fixed copy
  /// and no retry. The catch-all returns a generic localized message, never the
  /// adapter's `logMessage`: the end user never sees a developer detail.
  String toTranslated(BuildContext context) => switch (this) {
    LegacyRescuePinRejectedFailure() => context.loc.rescuePinWrong,
    LegacyRescuePinLockedFailure(:final remainingSeconds) =>
      context.loc.rescuePinLocked(remainingSeconds),
    LegacyRescuePinUnavailableFailure() => context.loc.rescuePinUnavailable,
    LegacyRescueStoreUnreadableFailure() ||
    LegacyRescueStoreAmbiguousFailure() ||
    LegacyRescueUnexpectedFailure() => context.loc.rescueUnexpectedMessage,
  };
}

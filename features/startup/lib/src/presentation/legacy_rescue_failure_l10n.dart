import 'package:startup/src/domain/app_startup_failure.dart';
import 'package:startup/src/l10n.dart';
import 'package:flutter/widgets.dart';

extension LegacyRescueFailureL10n on LegacyRescueFailure {
  /// The only place a rescue failure reaches user copy.
  ///
  /// The catch-all returns a generic localized message, never the adapter's
  /// `logMessage`: the end user never sees a developer detail.
  String toTranslated(BuildContext context) => switch (this) {
    LegacyRescueStoreUnreadableFailure() => context.loc.rescueUnreadableMessage,
    LegacyRescueStoreAmbiguousFailure() => context.loc.rescueAmbiguousMessage,
    LegacyRescuePinRejectedFailure() => context.loc.rescuePinWrong,
    LegacyRescuePinLockedFailure(:final remainingSeconds) =>
      context.loc.rescuePinLocked(remainingSeconds),
    LegacyRescuePinUnavailableFailure() => context.loc.rescuePinUnavailable,
    LegacyRescueSecretUnreadableFailure() => context.loc.rescueSecretUnreadable,
    LegacyRescueLabelsSaveCancelledFailure() =>
      context.loc.rescueLabelsSaveCancelled,
    LegacyRescueLabelsUnavailableFailure() =>
      context.loc.rescueLabelsUnavailable,
    LegacyRescueLabelsSnapshotUnavailableFailure() =>
      context.loc.rescueLabelsSnapshotUnavailable,
    LegacyRescueLabelsVerifyCancelledFailure() =>
      context.loc.rescueLabelsCancelled,
    LegacyRescueLabelsWrongFileFailure() => context.loc.rescueLabelsWrongFile,
    LegacyRescueLabelsFileUnreadableFailure() =>
      context.loc.rescueLabelsUnreadable,
    LegacyRescueLabelsPartialFileFailure() => context.loc.rescueLabelsPartial,
    LegacyRescueLabelsOutdatedFailure() => context.loc.rescueLabelsOutdated,
    LegacyRescueUnexpectedFailure() => context.loc.rescueUnexpectedMessage,
  };
}

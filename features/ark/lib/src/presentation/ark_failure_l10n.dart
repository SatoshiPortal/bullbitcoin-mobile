import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';

import '../ark_amount.dart' show formatArkObservedSats;
import '../domain/ark_failure.dart';

extension ArkFailureL10n on ArkFailure {
  /// The failure of a request as its page shows it: a rejected request is
  /// worded by the page itself, any other failure by [toTranslated].
  ArkRequestFailure toRequestFailure(BuildContext context) => switch (this) {
    ArkChildCollisionFailure() ||
    ArkInvalidRequestFailure() => const ArkRequestRejected(),
    ArkPaymentInsufficientFundsFailure() ||
    ArkExitAwaitingFeesFailure() ||
    ArkExitFeesUnfundedFailure() ||
    ArkBoardBelowMinimumFailure() => ArkRequestFailed(
      toTranslated(context),
      isAmountError: true,
    ),
    ArkDisabledFailure() ||
    ArkReviewExpiredFailure() ||
    ArkOperationBusyFailure() ||
    ArkAccountRecoveryFailure() ||
    ArkSubmissionUncertainFailure() ||
    ArkPrivacyDisclosureFailure() ||
    ArkReminderUnavailableFailure() ||
    ArkReminderMigrationFailure() ||
    ArkServiceUnavailableFailure() ||
    ArkFeatureStorageFailure() ||
    ArkNetworkUnavailableFailure() ||
    ArkUnexpectedFailure() => ArkRequestFailed(toTranslated(context)),
  };

  String toTranslated(BuildContext context) {
    final l10n = arkLocalizationsOf(context);
    return switch (this) {
      ArkChildCollisionFailure() || ArkInvalidRequestFailure() => l10n.invalid,
      ArkDisabledFailure() => l10n.disabled,
      ArkReviewExpiredFailure() => l10n.expired,
      ArkOperationBusyFailure() => l10n.busy,
      ArkAccountRecoveryFailure() => l10n.recovery,
      ArkPaymentInsufficientFundsFailure() ||
      ArkExitAwaitingFeesFailure() => l10n.insufficient,
      ArkExitFeesUnfundedFailure(:final amount) => l10n.exitFeesUnfunded(
        formatArkObservedSats(context, amount),
      ),
      ArkBoardBelowMinimumFailure(:final minimum) => l10n.boardMinimum(
        minimum.value.toInt(),
      ),
      ArkSubmissionUncertainFailure() => l10n.uncertain,
      ArkPrivacyDisclosureFailure() => l10n.privacy,
      ArkReminderUnavailableFailure() => l10n.notificationsUnavailable,
      ArkReminderMigrationFailure() => l10n.reminderMigrationPending,
      ArkServiceUnavailableFailure() ||
      ArkFeatureStorageFailure() ||
      ArkNetworkUnavailableFailure() ||
      ArkUnexpectedFailure() => l10n.unavailable,
    };
  }
}

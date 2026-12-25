import 'package:wallet_import_pages/wallet_import_pages.dart'
    show ImportWatchOnlyIssue;
import 'package:flutter/widgets.dart';
import 'package:wallet_import/src/domain/import_failure.dart';

/// User-facing, localized message for each [ImportWatchOnlyFailure]. The
/// `sealed` switch makes a missing message a compile error. Never returns the
/// raw `logMessage`.
extension ImportWatchOnlyFailureL10n on ImportWatchOnlyFailure {
  ImportWatchOnlyIssue get issue => switch (this) {
    NoWalletSelectedFailure() => ImportWatchOnlyIssue.noWalletSelected,
    LabelRequiredFailure() => ImportWatchOnlyIssue.labelRequired,
    InvalidFormatFailure() => ImportWatchOnlyIssue.invalidFormat,
    ImportFailedFailure() => ImportWatchOnlyIssue.importFailed,
    NetworkMismatchFailure() => ImportWatchOnlyIssue.networkMismatch,
    WalletAlreadyExistsFailure() => ImportWatchOnlyIssue.alreadyExists,
  };

  String toTranslated(BuildContext context) => issue.message(context);
}

import 'package:bull_ui/bull_ui.dart';

import 'ark_l10n.dart' show arkLocalizationsOf;

/// Why an Ark request was refused: the page's own wording for a request Ark
/// rejects, or the host's already translated message for any other failure.
sealed class ArkRequestFailure {
  const ArkRequestFailure();

  bool get concernsAmount => switch (this) {
    ArkRequestRejected() => true,
    ArkRequestFailed(:final isAmountError) => isAmountError,
  };

  String text(BuildContext context);
}

/// Ark rejected the destination or the amount.
final class ArkRequestRejected extends ArkRequestFailure {
  const ArkRequestRejected();

  @override
  String text(BuildContext context) => arkLocalizationsOf(context).arkInvalid;
}

/// A failure the host has already translated.
final class ArkRequestFailed extends ArkRequestFailure {
  final String message;
  final bool isAmountError;

  const ArkRequestFailed(this.message, {this.isAmountError = false});

  @override
  String text(BuildContext context) => message;
}

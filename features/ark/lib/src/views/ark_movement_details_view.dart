import 'package:ark/ark.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:intl/intl.dart';
import 'package:primitives/primitives.dart';

import '../presentation/ark_l10n.dart';
import '../presentation/ark_movement_l10n.dart';
import '../ark_amount.dart';
import '../ark_short_id.dart';

/// One observed Ark movement, laid out like the app's transaction details:
/// direction badge, what happened, the amount, then the details table.
class ArkMovementDetailsView extends StatelessWidget {
  final ArkMovement movement;

  /// Leaves straight for the app's home, as after a finished flow; without
  /// it, closing returns to the previous page.
  final VoidCallback? onClose;

  const ArkMovementDetailsView({
    super.key,
    required this.movement,
    this.onClose,
  });

  /// Boards and Lightning receipts add to Ark, exits leave it; a payment can
  /// be either, and a renewal moves funds within Ark.
  bool? get _incoming => switch (movement.kind) {
    ArkMovementKind.board || ArkMovementKind.lightningReceive => true,
    ArkMovementKind.exit => false,
    ArkMovementKind.payment ||
    ArkMovementKind.renewal ||
    ArkMovementKind.unknown => null,
  };

  ArkMovementDetailRowData _copyable(String label, String value) =>
      ArkMovementDetailRowData(
        label: label,
        displayValue: arkShortId(value),
        copyValue: value,
      );

  @override
  Widget build(BuildContext context) {
    final l10n = context.loc;
    final incoming = _incoming;
    final txid = movement.transactionId;
    final fee = movement.fee;
    final amount = movement.amount;
    // Where the funds arrived for money coming in, where they went otherwise.
    final address = switch (incoming) {
      true => movement.receivedOn.firstOrNull,
      _ => movement.sentTo.firstOrNull,
    };
    // Coming in, the amount is what arrived. Within Ark (a renewal) or out
    // while pending, what arrives is the amount less its fee.
    final received = switch ((incoming, amount, fee)) {
      (true, _, _) => amount,
      (false, _, _) when movement.status != ArkMovementStatus.pending => null,
      (_, final amount?, final fee?) when fee.value <= amount.value => Sats(
        amount.value - fee.value,
      ),
      _ => null,
    };
    final confirmed = movement.status == ArkMovementStatus.successful
        ? movement.completedAt
        : null;
    final locale = Localizations.localeOf(context).toString();
    final close = onClose;
    return PopScope<Object?>(
      // Opened from a finished flow: back goes home directly, never through
      // the flow's own screen.
      canPop: close == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) close?.call();
      },
      child: ArkMovementDetailsPage(
        data: ArkMovementDetailsData(
          incoming: incoming,
          failed: movement.status == ArkMovementStatus.failed,
          kind: movement.kind.toTranslated(context),
          amount: formatArkObservedSats(context, movement.amount),
          rows: [
            if (txid != null && txid.trim().isNotEmpty)
              _copyable(l10n.transactionId, txid),
            // As the app's transaction details: money coming in
            // names the wallet it reached, anything else the
            // wallet it left.
            ArkMovementDetailRowData(
              label: incoming == true
                  ? l10n.movementToWallet
                  : l10n.movementFromWallet,
              displayValue: l10n.title,
            ),
            if (address != null) _copyable(l10n.movementAddress, address),
            if (incoming != true)
              ArkMovementDetailRowData(
                label: l10n.movementAmountSent,
                displayValue: formatArkObservedSats(context, movement.amount),
              ),
            if (received != null)
              ArkMovementDetailRowData(
                label: l10n.movementAmountReceived,
                displayValue: formatArkSats(context, received),
              ),
            // Bark records only off-chain fees on a movement. An
            // exit pays on-chain, so its 0 would be misleading.
            if (incoming != true &&
                fee != null &&
                movement.kind != ArkMovementKind.exit)
              ArkMovementDetailRowData(
                label: l10n.movementFee,
                displayValue: formatArkSats(context, fee),
              ),
            ArkMovementDetailRowData(
              label: l10n.movementStatus,
              displayValue: movement.status.toTranslated(context),
            ),
            if (confirmed != null)
              ArkMovementDetailRowData(
                label: l10n.movementConfirmationTime,
                displayValue: DateFormat.yMMMMd(locale)
                    .add_jm()
                    .format(confirmed.toLocal()),
              ),
          ],
        ),
        copy: ArkMovementDetailsCopy(
          movementDetailsTitle: l10n.movementDetailsTitle,
          copied: l10n.copied,
        ),
        onClose: close ?? () => Navigator.pop(context),
      ),
    );
  }
}

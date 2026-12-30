import 'package:address_view/address_view.dart' show AddressIdentifierSheet;
import 'package:ark/ark.dart';
import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart';

import '../ark_amount.dart';
import '../domain/ark_fee_breakdown.dart';
import '../domain/ark_movement_direction.dart';
import '../domain/resolve_ark_movement_address_usecase.dart';

/// One observed Ark movement, without inventing a settlement or a date.
class ArkMovementDetailsView extends StatelessWidget {
  final ArkMovement movement;
  final ResolveArkMovementAddressUsecase resolveAddress;
  final BullShareIdentifier shareIdentifier;

  /// Leaves straight for the app's home, as after a finished flow; without
  /// it, closing returns to the previous page.
  final VoidCallback? onClose;

  const ArkMovementDetailsView({
    super.key,
    required this.movement,
    this.onClose,
    this.resolveAddress = const ResolveArkMovementAddressUsecase(),
    this.shareIdentifier = BullIdentifierShare.share,
  });

  Future<void> _openDestination(BuildContext context, String address) async {
    final destination = await resolveAddress.execute(address);
    if (!context.mounted) return;
    final loc = context.loc;
    if (destination == null) {
      await copyWithFeedback(context, address, loc.copied);
      return;
    }
    await AddressIdentifierSheet.show(
      context,
      title: loc.movementAddress,
      address: address,
      network: destination.explorer,
      copyLabel: loc.copy,
      copiedMessage: loc.copied,
      shareLabel: loc.detailsShare,
      explorerLabel: loc.detailsViewInExplorer,
      failureMessage: loc.operationFailed,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.loc;
    final incoming = switch (movement.displayDirection) {
      ArkMovementDirection.incoming => true,
      ArkMovementDirection.outgoing => false,
      ArkMovementDirection.unknown => null,
    };
    final txid = movement.transactionId;
    final fees = ArkFeeBreakdown.forMovement(
      movement,
      incoming: incoming == true,
    );
    final amount = movement.amount;
    // Where the funds arrived for money coming in, where they went otherwise.
    final address = switch (incoming) {
      true => movement.receivedOn.firstOrNull,
      _ => movement.sentTo.firstOrNull,
    };
    final confirmed = movement.status == ArkMovementStatus.successful
        ? movement.completedAt
        : null;
    final quotedRecipient = movement.pendingRecipientAmount;
    String formatFee(Sats fee) => incoming == false
        ? arkDetailsDebit(context, fee)
        : formatArkObservedSats(context, fee);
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
          title: switch (movement.kind) {
            ArkMovementKind.payment
                when incoming == false &&
                    movement.status == ArkMovementStatus.successful =>
              ArkMovementDetailsTitle.paymentSent,
            ArkMovementKind.payment => ArkMovementDetailsTitle.payment,
            ArkMovementKind.board => ArkMovementDetailsTitle.board,
            ArkMovementKind.renewal => ArkMovementDetailsTitle.renewal,
            ArkMovementKind.exit => ArkMovementDetailsTitle.exit,
            ArkMovementKind.lightningReceive =>
              ArkMovementDetailsTitle.lightningReceive,
            ArkMovementKind.expiryPayout =>
              ArkMovementDetailsTitle.expiryPayout,
            ArkMovementKind.unknown => ArkMovementDetailsTitle.unknown,
          },
          incoming: incoming,
          sats: amount?.value,
          hidden: !arkAmountsVisible(context),
          unfundedBoard: movement.isUnfundedBoard,
          outcomeUnknown: movement.status == ArkMovementStatus.unknown,
          notice: switch ((movement.kind, movement.status)) {
            (ArkMovementKind.expiryPayout, ArkMovementStatus.pending) =>
              ArkMovementDetailsNotice.payoutPending,
            (ArkMovementKind.expiryPayout, ArkMovementStatus.successful) =>
              ArkMovementDetailsNotice.payoutPaid,
            (ArkMovementKind.expiryPayout, ArkMovementStatus.failed) =>
              ArkMovementDetailsNotice.payoutNone,
            _ => null,
          },
          rows: [
            if (confirmed != null) ArkMovementDateRow(confirmed),
            if (txid != null && txid.trim().isNotEmpty)
              ArkMovementTransactionRow(
                transactionId: txid,
                onTap: () => BullBottomSheet.show<void>(
                  context: context,
                  child: BullIdentifierSheet(
                    title: l10n.transactionId,
                    value: txid,
                    copyLabel: l10n.copy,
                    copiedMessage: l10n.copied,
                    splitTransactionId: true,
                    shareLabel: l10n.detailsShare,
                    onShare: () async {
                      final result = await shareIdentifier(context, txid);
                      if (result is Err && context.mounted) {
                        BullSnackBar.show(
                          context,
                          message: l10n.operationFailed,
                        );
                      }
                    },
                  ),
                ),
              ),
            // As the app's transaction details: money coming in
            // names the wallet it reached, anything else the
            // wallet it left.
            ArkMovementWalletRow(incoming: incoming == true),
            if (address != null && address.isNotEmpty)
              ArkMovementAddressRow(
                address: address,
                onTap: () => _openDestination(context, address),
              ),
            if (movement.status != ArkMovementStatus.unknown)
              ArkMovementStatusRow(switch (movement.status) {
                ArkMovementStatus.pending => ArkMovementDisplayStatus.pending,
                ArkMovementStatus.successful =>
                  ArkMovementDisplayStatus.successful,
                ArkMovementStatus.failed => ArkMovementDisplayStatus.failed,
                ArkMovementStatus.unknown => ArkMovementDisplayStatus.unknown,
              }),
            if (fees != null)
              ArkMovementFeeRow(
                sats: fees.total.value,
                debit: incoming == false,
                onTap: () => showArkDetailsFees(
                  context,
                  fees,
                  formatFee: formatFee,
                  afterTotal: [
                    if (quotedRecipient != null)
                      BullFeeLine(
                        label: l10n.movementAmountReceived,
                        value: formatArkObservedSats(context, quotedRecipient),
                      ),
                  ],
                ),
              ),
          ],
        ),
        onClose: close ?? () => Navigator.pop(context),
      ),
    );
  }
}

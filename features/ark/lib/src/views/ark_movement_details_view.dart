import 'package:address_view/address_view.dart' show AddressIdentifierSheet;
import 'package:ark/ark.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:intl/intl.dart';
import 'package:primitives/primitives.dart';

import '../presentation/ark_l10n.dart';
import '../presentation/ark_movement_l10n.dart';
import '../ark_amount.dart';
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

  /// Boards and Lightning receipts add to Ark, exits leave it; a payment can
  /// be either, and a renewal moves funds within Ark.
  bool? get _incoming => switch (movement.direction) {
    ArkMovementDirection.incoming => true,
    ArkMovementDirection.outgoing => false,
    ArkMovementDirection.unknown => switch (movement.kind) {
      ArkMovementKind.board || ArkMovementKind.lightningReceive => true,
      ArkMovementKind.exit => false,
      ArkMovementKind.payment when movement.sentTo.isNotEmpty => false,
      _ => null,
    },
  };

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
    final incoming = _incoming;
    final txid = movement.transactionId;
    final fee = movement.fee;
    final amount = movement.amount;
    // Where the funds arrived for money coming in, where they went otherwise.
    final address = switch (incoming) {
      true => movement.receivedOn.firstOrNull,
      _ => movement.sentTo.firstOrNull,
    };
    final confirmed = movement.status == ArkMovementStatus.successful
        ? movement.completedAt
        : null;
    final locale = bullDateLocale(context);
    final amountsVisible = arkAmountsVisible(context);
    final quotedRecipient =
        movement.status == ArkMovementStatus.pending &&
            amount != null &&
            fee != null &&
            fee.value <= amount.value
        ? Sats(amount.value - fee.value)
        : null;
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
          amount: amount == null
              ? null
              : amountsVisible
              ? NumberFormat.decimalPattern(locale).format(amount.value.toInt())
              : l10n.hiddenAmount,
          unit: BitcoinUnit.sats.code.toUpperCase(),
          hideSign: !amountsVisible || movement.isUnfundedBoard,
          notice: movement.status == ArkMovementStatus.unknown
              ? BullNotice(body: l10n.operationUnknown, tinted: true)
              : null,
          rows: [
            if (confirmed != null)
              ArkMovementDetailRowData(
                label: l10n.detailsDate,
                displayValue: DateFormat.yMMMd(locale)
                    .add_jm()
                    .format(confirmed.toLocal()),
              ),
            if (txid != null && txid.trim().isNotEmpty)
              ArkMovementDetailRowData(
                label: l10n.transactionId,
                displayValue: bullShortIdentifier(txid),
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
            ArkMovementDetailRowData(
              label: incoming == true
                  ? l10n.movementToWallet
                  : l10n.movementFromWallet,
              displayValue: l10n.title,
            ),
            if (address != null && address.isNotEmpty)
              ArkMovementDetailRowData(
                label: l10n.movementAddress,
                displayValue: bullShortIdentifier(address),
                onTap: () => _openDestination(context, address),
              ),
            if (movement.status != ArkMovementStatus.unknown)
              ArkMovementDetailRowData(
                label: l10n.movementStatus,
                displayValue: movement.status.toTranslated(context),
              ),
            // Bark records only off-chain fees on a movement. An
            // exit pays on-chain, so its 0 would be misleading.
            if (incoming != true &&
                fee != null &&
                fee.value > BigInt.zero &&
                movement.kind != ArkMovementKind.exit)
              ArkMovementDetailRowData(
                label: l10n.movementFee,
                displayValue: formatArkObservedSats(context, fee),
                onTap: () => BullBottomSheet.show<void>(
                  context: context,
                  child: BullFeeSheet(
                    title: l10n.movementFee,
                    rows: const [],
                    total: BullFeeLine(
                      label: l10n.movementFee,
                      value: formatArkObservedSats(context, fee),
                    ),
                    afterTotal: [
                      if (quotedRecipient != null)
                        BullFeeLine(
                          label: l10n.movementAmountReceived,
                          value: formatArkObservedSats(
                            context,
                            quotedRecipient,
                          ),
                        ),
                    ],
                    explanation: '',
                  ),
                ),
              ),
          ],
        ),
        copy: ArkMovementDetailsCopy(
          movementDetailsTitle: switch (movement.kind) {
            ArkMovementKind.payment
                when incoming == false &&
                    movement.status == ArkMovementStatus.successful =>
              l10n.detailsPaymentSent,
            ArkMovementKind.payment => l10n.detailsPayment,
            ArkMovementKind.board => l10n.boardToArk,
            _ => movement.kind.toTranslated(context),
          },
          copied: l10n.copied,
        ),
        onClose: close ?? () => Navigator.pop(context),
      ),
    );
  }
}

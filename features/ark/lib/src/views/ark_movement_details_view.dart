import 'package:address_view/address_view.dart' show AddressIdentifierSheet;
import 'package:ark/ark.dart';
import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart';
import 'package:transactions_pages/transactions_pages.dart'
    show shareTransactionIdentifier;

import '../ark_amount.dart';
import '../domain/ark_fee_breakdown.dart';
import '../domain/ark_movement_direction.dart';
import '../domain/resolve_ark_movement_address_usecase.dart';

/// One observed Ark movement, without inventing a settlement or a date.
class ArkMovementDetailsView extends StatefulWidget {
  final ArkMovement movement;
  final ResolveArkMovementAddressUsecase resolveAddress;
  final BullShareIdentifier shareIdentifier;

  /// An exit that ended because its VTXOs were spent first.
  final bool canceled;

  /// Leaves straight for the app's home, as after a finished flow; without
  /// it, closing returns to the previous page.
  final VoidCallback? onClose;

  /// Refreshes Ark and returns this movement as it is now, or null when it
  /// could not be read; without it, pulling down changes nothing.
  final Future<ArkMovement?> Function()? onRefresh;

  const ArkMovementDetailsView({
    super.key,
    required this.movement,
    this.canceled = false,
    this.onClose,
    this.onRefresh,
    this.resolveAddress = const ResolveArkMovementAddressUsecase(),
    this.shareIdentifier = BullIdentifierShare.share,
  });

  @override
  State<ArkMovementDetailsView> createState() => _ArkMovementDetailsViewState();
}

class _ArkMovementDetailsViewState extends State<ArkMovementDetailsView> {
  late ArkMovement _movement = widget.movement;

  @override
  void didUpdateWidget(ArkMovementDetailsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.movement, widget.movement)) {
      _movement = widget.movement;
    }
  }

  Future<void> _refresh() async {
    final fresh = await widget.onRefresh?.call();
    if (mounted && fresh != null) setState(() => _movement = fresh);
  }

  Future<void> _openDestination(BuildContext context, String address) async {
    final destination = await widget.resolveAddress.execute(address);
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
    final movement = _movement;
    final incoming = switch (movement.displayDirection) {
      ArkMovementDirection.incoming => true,
      ArkMovementDirection.outgoing => false,
      ArkMovementDirection.unknown => null,
    };
    final board = movement.kind == ArkMovementKind.board;
    final boardTotal = movement.boardTotal;
    // The transaction of a Board left before funding was never sent.
    final txid = movement.isUnfundedBoard ? null : movement.transactionId;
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
    // The amount of a Board is already what arrives, its fees taken.
    final quotedRecipient = board ? amount : movement.pendingRecipientAmount;
    // A Board arrives in Ark, but the user paid for it.
    final paid = incoming == false || board;
    String formatFee(Sats fee) => paid
        ? arkDetailsDebit(context, fee)
        : formatArkObservedSats(context, fee);
    final close = widget.onClose;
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
          confirmations: movement.confirmations,
          status: switch (movement.status) {
            ArkMovementStatus.pending => ArkMovementDisplayStatus.pending,
            ArkMovementStatus.successful => ArkMovementDisplayStatus.successful,
            ArkMovementStatus.failed when widget.canceled =>
              ArkMovementDisplayStatus.canceled,
            ArkMovementStatus.failed => ArkMovementDisplayStatus.failed,
            ArkMovementStatus.unknown => ArkMovementDisplayStatus.unknown,
          },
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
                onShare: () => shareTransactionIdentifier(
                  context,
                  txid,
                  share: widget.shareIdentifier,
                ),
              ),
            // As the app's transaction details: money coming in
            // names the wallet it reached, anything else the
            // wallet it left.
            ArkMovementWalletRow(incoming: incoming == true),
            if (board && !movement.isUnfundedBoard)
              ArkMovementSourceRow(sats: boardTotal?.value),
            if (address != null && address.isNotEmpty)
              ArkMovementAddressRow(
                address: address,
                invoice: address.toLowerCase().startsWith('ln'),
                onTap: () => _openDestination(context, address),
              ),
            if (fees != null)
              ArkMovementFeeRow(
                sats: fees.total.value,
                debit: paid,
                onTap: () => showArkDetailsFees(
                  context,
                  fees,
                  formatFee: formatFee,
                  afterTotal: [
                    if (boardTotal != null)
                      BullFeeLine(
                        label: l10n.boardTotalDebit,
                        value: formatFee(boardTotal),
                      ),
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
        onRefresh: _refresh,
      ),
    );
  }
}

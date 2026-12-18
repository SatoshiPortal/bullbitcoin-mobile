import 'package:address_view/address_view.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' show Image;
import 'package:receive/src/presentation/bloc/receive_bloc.dart';
import 'package:receive/src/presentation/receive_failure_l10n.dart';
import 'package:receive/src/receive_localizations.dart';
import 'package:receive/src/widgets/receive_advanced_settings.dart';
import 'package:receive/src/widgets/receive_request_amount.dart';
import 'package:swaps/order_swaps.dart' show OrderSwapRecord;
import 'package:swaps/swaps.dart' show SwapFeePercent;

class ReceiveQrContainer extends StatefulWidget {
  final Widget Function(OrderSwapRecord)? orderSwapUnderReview;
  final void Function(BuildContext)? openPayjoinSettings;

  const ReceiveQrContainer({
    super.key,
    this.orderSwapUnderReview,
    this.openPayjoinSettings,
  });

  @override
  State<ReceiveQrContainer> createState() => _ReceiveQrContainerState();
}

class _ReceiveQrContainerState extends State<ReceiveQrContainer> {
  @override
  Widget build(BuildContext context) {
    final bloc = context.watch<ReceiveBloc>();
    final state = bloc.state;
    final loc = context.loc;
    final lightning = state.isLightning;
    final order = state.orderSwap;
    final swap = lightning && order == null ? state.lightningSwap : null;
    final address = state.addressOrInvoiceOnly;
    final clipboard = state.clipboardData;
    final addressStyle = context.bullType.body.copyWith(
      decorationThickness: 1.5,
    );
    final failure = state.failure;

    return ReceiveQrPage(
      isLightning: lightning,
      qrPayload: state.displayQrData,
      qrLabel: loc.receiveQrCode,
      addressLabel: lightning ? loc.receiveInvoice : loc.receiveAddress,
      addressText: address,
      copyAddressLabel: loc.copyDialogButton,
      address: lightning
          ? ReceiveInvoicePreview(
              data: address,
              title: loc.invoiceViewerTitle,
              copyLabel: loc.viewerTapToCopy,
              copiedMessage: loc.copiedToClipboard,
              clipboardText: clipboard,
            )
          : AddressViewer(
              address,
              clipboardText: clipboard,
              style: addressStyle,
            ),
      onOpenAddress: () {
        if (lightning) {
          ReceiveInvoicePreview.showDetail(
            context,
            data: address,
            title: loc.invoiceViewerTitle,
            copyLabel: loc.viewerTapToCopy,
            copiedMessage: loc.copiedToClipboard,
            clipboardText: clipboard,
          );
        } else {
          // As in transaction details: the full address and its actions.
          // The link is what the QR holds, so the amount, the note and
          // Payjoin travel with it and the sender's amount is locked.
          final network = state.wallet?.network;
          final onExplorer = AddressIdentifierSheet.explorerAction(
            context,
            address: address,
            network: network,
            failureMessage: loc.oopsSomethingWentWrong,
          );
          ReceiveAddressSheet.show(
            context,
            builder: (_) => ReceiveAddressSheet(
              title: loc.receiveAddress,
              address: address,
              copyLabel: loc.receiveCopyAddress,
              copiedMessage: loc.copiedToClipboard,
              request: clipboard,
              shareLabel: loc.detailsShare,
              onShare: AddressIdentifierSheet.shareAction(
                context,
                address: clipboard,
                failureMessage: loc.oopsSomethingWentWrong,
              ),
              explorerLabel: onExplorer == null
                  ? null
                  : loc.detailsViewInExplorer,
              onExplorer: onExplorer,
            ),
          );
        }
      },
      onCopyAddress: () => _copy(context, clipboard),
      // Bitcoin and Liquid copy from the address sheet; Lightning keeps
      // its Copy invoice button.
      copyAddressButtonLabel: lightning ? loc.receiveCopyInvoice : null,
      openAddressLabel: lightning ? null : loc.receiveAddress,
      moreOptionsLabel: lightning ? null : loc.receiveMoreOptions,
      fewerOptionsLabel: loc.receiveFewerOptions,
      optionsInitiallyExpanded:
          (state.confirmedAmountSat ?? 0) > 0 || state.confirmedNote.isNotEmpty,
      orderReview: order != null && order.order?.requiresManualReview == true
          ? widget.orderSwapUnderReview?.call(order)
          : null,
      // Prototype `r-btc-more`: the amount is a row that opens its sheet.
      amountInput: lightning ? null : const ReceiveRequestAmountField(),
      invoice: lightning
          ? ReceiveInvoiceData(
              amount: _amount(
                state,
                state.lightningAmountSat ?? state.confirmedAmountSat ?? 0,
              ),
              amountLabel: loc.amountLabel,
              fees: _optionalAmount(state, state.lightningFeeSat),
              feesLabel: loc.receiveFees,
              net: _optionalAmount(state, state.lightningReceivedSat),
              netLabel: loc.receiveYouReceive,
              editLabel: loc.receiveEditAmount,
              editShortLabel: loc.receiveEdit,
              feeDetailsLabel: loc.receiveFeeDetails,
              noteLabel: loc.receiveMessage,
              note: state.confirmedNote,
            )
          : null,
      onEditAmount: () => context.pop(),
      onShowFees: () => ReceiveFeesSection.show(
        context,
        child: BlocProvider.value(
          value: bloc,
          child: const ReceiveFeesContainer(),
        ),
      ),
      disclosure: state.wallet?.isLiquid == true
          ? ReceiveLiquidDisclosure(
              label: loc.receiveLiquidRiskDisclosureLabel,
              semanticLabel: loc.liquidRiskDisclosureSemanticLabel,
              title: loc.liquidRiskDisclosureTitle,
              body: loc.liquidRiskDisclosureBody,
              closeLabel: loc.closeDialogButton,
            )
          : null,
      advancedSettings: lightning
          ? null
          : ReceiveAdvancedSettings(
              openPayjoinSettings: widget.openPayjoinSettings,
              inline: true,
            ),
      walletPicker: lightning ? null : const ReceiveWalletPickerField(),
      qrLogo: _qrLogo(context),
      warningId: swap?.id,
      warnings: [
        if (swap != null && swap.showFeeWarning())
          (
            title: loc.receiveHighFeeWarning,
            description: loc.receiveHighFeeWarningDescription(
              swap.getFeeAsPercentOfAmount().toStringAsFixed(2),
            ),
          ),
        if (swap != null && swap.isProviderFeeHigh)
          (
            title: loc.receiveHighProviderFeeWarning,
            description: loc.receiveHighProviderFeeWarningDescription(
              swap.providerFeePercent.toStringAsFixed(2),
            ),
          ),
      ],
      showInvoiceAnywayLabel: loc.receiveShowInvoiceAnyway,
      addressFailure: !lightning && state.qrData.isEmpty
          ? failure?.toTranslated(context)
          : null,
      retryLabel: loc.retry,
      onRetry: () => bloc.add(const ReceiveAddressRetried()),
    );
  }
}

ReceiveAmountData _amount(ReceiveState state, int sats) =>
    (sats: sats, fiat: state.formattedFiatOf(sats));

ReceiveAmountData? _optionalAmount(ReceiveState state, int? sats) =>
    sats == null ? null : _amount(state, sats);

void _copy(BuildContext context, String text) {
  Clipboard.setData(ClipboardData(text: text));
  showReceiveCopiedMessage(context, context.loc.copiedToClipboard);
}

/// The Bull mark at the centre of a QR, in the QR's own ink: Bull QR codes
/// are black only.
Widget _qrLogo(BuildContext context) =>
    Image(image: BullBrandAssets.mark, color: context.bull.onSurfaceFixed);

class ReceiveFeesContainer extends StatelessWidget {
  const ReceiveFeesContainer({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ReceiveBloc>().state;
    final loc = context.loc;
    final total = state.lightningFeeSat;
    final swap = state.getSwap;
    final fees = swap?.fees;
    final reference =
        state.orderSwap?.order?.orderNumber.toString() ?? swap?.id;
    ReceiveFeeData row(String label, int sats) =>
        (label: label, amount: _amount(state, sats));
    final boltz = state.orderSwap == null;
    return ReceiveFeesSection(
      title: loc.receiveFeeDetails,
      onClose: () => Navigator.of(context).pop(),
      pending: total == null,
      total: total == null ? null : row(loc.receiveTotalFee, total),
      closeLabel: loc.closeDialogButton,
      fees: [
        if (fees != null && boltz) ...[
          row(
            loc.receiveTransferFee,
            fees.boltzPercent != null
                ? fees.boltzFeeFromPercent(swap?.amountSat ?? 0)
                : fees.boltzFee ?? 0,
          ),
          if (fees.lockupFee case final amount?)
            row(loc.receiveSendNetworkFee, amount),
          if (fees.refundFee ?? fees.claimFee case final amount?)
            row(loc.receiveNetworkFee, amount),
          if (fees.serverNetworkFees case final amount?)
            row(loc.receiveServerNetworkFees, amount),
        ],
      ],
      explanation: loc.receiveFeeExplanation,
      referenceLabel: boltz ? loc.receiveSwapId : loc.swapTransferTitle,
      reference: reference,
      copyLabel: loc.copyDialogButton,
      onCopyReference: reference == null
          ? null
          : () => _copy(context, reference),
    );
  }
}

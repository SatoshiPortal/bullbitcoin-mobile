import 'package:address_view/address_view.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:primitives/primitives.dart' show FormatAmount, StringFormatting;
import 'package:receive/src/presentation/bloc/receive_bloc.dart';
import 'package:receive/src/presentation/receive_failure_l10n.dart';
import 'package:receive/src/ui/receive_localizations.dart';
import 'package:receive/src/ui/widgets/receive_advanced_settings.dart';
import 'package:receive/src/ui/widgets/receive_amount_input.dart';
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
  final _amountFocus = FocusNode();

  @override
  void dispose() {
    _amountFocus.dispose();
    super.dispose();
  }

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
      enlargeLabel: loc.receiveEnlargeQr,
      onEnlarge: state.canOpenEnlargedQr
          ? () => _showEnlargedQr(context, bloc)
          : null,
      addressLabel: lightning ? loc.receiveInvoice : loc.receiveAddress,
      addressText: address,
      copyAddressLabel: loc.copyDialogButton,
      address: lightning
          ? BullInvoiceViewer(
              address,
              title: loc.invoiceViewerTitle,
              copyLabel: loc.viewerTapToCopy,
              copiedMessage: loc.copiedToClipboard,
              clipboardText: clipboard,
              style: addressStyle,
            )
          : AddressViewer(
              address,
              clipboardText: clipboard,
              style: addressStyle,
            ),
      onOpenAddress: () {
        if (lightning) {
          BullInvoiceViewer.showDetail(
            context,
            data: address,
            title: loc.invoiceViewerTitle,
            copyLabel: loc.viewerTapToCopy,
            copiedMessage: loc.copiedToClipboard,
            clipboardText: clipboard,
          );
        } else {
          AddressViewer.showDetail(
            context,
            data: address,
            clipboardText: clipboard,
          );
        }
      },
      onCopyAddress: () => _copy(context, clipboard),
      orderReview: order != null && order.order?.requiresManualReview == true
          ? widget.orderSwapUnderReview?.call(order)
          : null,
      amountLabel: loc.amountLabel,
      amountInput: lightning
          ? null
          : ReceiveAmountInput(
              focusNode: _amountFocus,
              live: true,
              inCard: true,
            ),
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
              feeDetailsLabel: loc.receiveFeeDetails,
              noteLabel: loc.receiveMessage,
              note: state.confirmedNote,
            )
          : null,
      onEditAmount: () => context.pop(),
      onShowFees: () => BullBottomSheet.show<void>(
        context: context,
        child: BlocProvider.value(
          value: bloc,
          child: const ReceiveFeesContainer(),
        ),
      ),
      disclosure: state.wallet?.isLiquid == true
          ? BullDisclosureLink(
              label: loc.receiveLiquidRiskDisclosureLabel,
              semanticLabel: loc.liquidRiskDisclosureSemanticLabel,
              title: loc.liquidRiskDisclosureTitle,
              body: loc.liquidRiskDisclosureBody,
              closeLabel: loc.closeDialogButton,
            )
          : null,
      advancedSettings: lightning
          ? null
          : ReceiveAdvancedSettingsLink(
              openPayjoinSettings: widget.openPayjoinSettings,
            ),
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
  BullSnackBar.show(context, message: context.loc.copiedToClipboard);
}

Future<void> _showEnlargedQr(
  BuildContext context,
  ReceiveBloc bloc,
) => BullDialog.show<void>(
  context: context,
  fullscreen: true,
  padding: EdgeInsets.zero,
  barrierColor: context.bull.scrim.withValues(alpha: 0.88),
  builder: (_) => BlocBuilder<ReceiveBloc, ReceiveState>(
    bloc: bloc,
    builder: (context, state) => ReceiveEnlargedQrPage(
      data: state.displayQrData,
      caption: state.isLightning
          ? '${context.loc.receiveLightningInvoice} · ${FormatAmount.sats(state.lightningAmountSat ?? state.confirmedAmountSat ?? 0)}'
          : '${state.wallet?.displayLabel(context) ?? ''} · ${StringFormatting.truncateMiddle(state.addressOrInvoiceOnly)}',
      closeLabel: context.loc.closeDialogButton,
      onClose: () => Navigator.of(context).pop(),
    ),
  ),
);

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
    return ReceiveFeesSection(
      title: loc.receiveFees,
      onClose: () => Navigator.of(context).pop(),
      pending: total == null,
      fees: [
        if (total != null) row(loc.receiveTotalFee, total),
        if (fees != null && state.orderSwap == null) ...[
          if (fees.lockupFee case final amount?)
            row(loc.receiveSendNetworkFee, amount),
          if (fees.refundFee ?? fees.claimFee case final amount?)
            row(loc.receiveNetworkFee, amount),
          if (fees.serverNetworkFees case final amount?)
            row(loc.receiveServerNetworkFees, amount),
          row(
            loc.receiveTransferFee,
            fees.boltzPercent != null
                ? fees.boltzFeeFromPercent(swap?.amountSat ?? 0)
                : fees.boltzFee ?? 0,
          ),
        ],
      ],
      explanation: loc.receiveFeeExplanation,
      referenceLabel: loc.swapTransferTitle,
      reference: reference,
      copyLabel: loc.copyDialogButton,
      onCopyReference: reference == null
          ? null
          : () => _copy(context, reference),
    );
  }
}

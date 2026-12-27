import 'package:address_view/address_view.dart';
import 'package:receive_pages/receive_pages.dart'
    show
        ReceiveAddressSheet,
        ReceiveAmountData,
        ReceiveFeeItem,
        ReceiveFeeKind,
        ReceiveFeeReferenceKind,
        ReceiveFeeWarningKind,
        ReceiveFeesSection,
        ReceiveInvoiceData,
        ReceiveInvoicePreview,
        ReceiveLiquidDisclosure,
        ReceiveQrPage,
        showReceiveCopiedMessage;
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
      addressText: address,
      address: lightning
          ? ReceiveInvoicePreview(data: address, clipboardText: clipboard)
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
              address: address,
              request: clipboard,
              onShare: AddressIdentifierSheet.shareAction(
                context,
                address: clipboard,
                failureMessage: loc.oopsSomethingWentWrong,
              ),
              onExplorer: onExplorer,
            ),
          );
        }
      },
      onCopyAddress: () => _copy(context, clipboard),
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
              fees: _optionalAmount(state, state.lightningFeeSat),
              net: _optionalAmount(state, state.lightningReceivedSat),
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
          ? const ReceiveLiquidDisclosure()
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
            kind: ReceiveFeeWarningKind.highTotalFee,
            percent: swap.getFeeAsPercentOfAmount(),
          ),
        if (swap != null && swap.isProviderFeeHigh)
          (
            kind: ReceiveFeeWarningKind.highProviderFee,
            percent: swap.providerFeePercent,
          ),
      ],
      addressFailure: !lightning && state.qrData.isEmpty
          ? failure?.toTranslated(context)
          : null,
      onRetry: () => bloc.add(const ReceiveAddressRetried()),
    );
  }
}

ReceiveAmountData _amount(ReceiveState state, int sats) => (
  sats: sats,
  fiat: state.fiatOf(sats),
  fiatCurrencyCode: state.fiatCurrencyCode,
);

ReceiveAmountData? _optionalAmount(ReceiveState state, int? sats) =>
    sats == null ? null : _amount(state, sats);

void _copy(BuildContext context, String text) {
  Clipboard.setData(ClipboardData(text: text));
  showReceiveCopiedMessage(context);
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
    final total = state.lightningFeeSat;
    final swap = state.getSwap;
    final fees = swap?.fees;
    final reference =
        state.orderSwap?.order?.orderNumber.toString() ?? swap?.id;
    ReceiveFeeItem row(ReceiveFeeKind kind, int sats) =>
        (kind: kind, amount: _amount(state, sats));
    final boltz = state.orderSwap == null;
    return ReceiveFeesSection(
      onClose: () => Navigator.of(context).pop(),
      pending: total == null,
      total: total == null ? null : _amount(state, total),
      transferFeePercent: boltz ? fees?.boltzPercent : null,
      fees: [
        if (fees != null && boltz) ...[
          row(
            ReceiveFeeKind.transfer,
            fees.boltzPercent != null
                ? fees.boltzFeeFromPercent(swap?.amountSat ?? 0)
                : fees.boltzFee ?? 0,
          ),
          if (fees.lockupFee case final amount?)
            row(ReceiveFeeKind.sendNetwork, amount),
          if (fees.refundFee ?? fees.claimFee case final amount?)
            row(ReceiveFeeKind.network, amount),
          if (fees.serverNetworkFees case final amount?)
            row(ReceiveFeeKind.serverNetwork, amount),
        ],
      ],
      referenceKind: boltz
          ? ReceiveFeeReferenceKind.swapId
          : ReceiveFeeReferenceKind.transfer,
      reference: reference,
      onCopyReference: reference == null
          ? null
          : () => _copy(context, reference),
    );
  }
}

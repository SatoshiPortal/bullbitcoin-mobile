import 'dart:async';

import 'package:address_view/address_view.dart' show AddressIdentifierSheet;
import 'package:ark/ark.dart'
    show ArkDestinationKind, ArkMovement, ArkReceiveDestination;
import 'package:ark_pages/ark_pages.dart';
import 'package:bull_pricer/bull_pricer.dart' show BitcoinPrice;
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart' show Builder, Image;
import 'package:primitives/primitives.dart' show Sats;
import 'package:receive_pages/receive_pages.dart';

import '../domain/ark_display_data_port.dart';
import '../presentation/ark_failure_l10n.dart';
import '../presentation/ark_receive_cubit.dart';

/// The host replaces the owner for full configuration/context changes.
class ArkReceiveView extends StatefulWidget {
  final ArkReceiveCubit cubit;
  final ArkDisplayData? displayData;

  /// Opens on the invoice side instead of the address.
  final bool lightning;

  /// Shows the payment the address or invoice was waiting for.
  final void Function(ArkMovement movement)? onReceived;
  const ArkReceiveView({
    super.key,
    required this.cubit,
    this.displayData,
    this.lightning = false,
    this.onReceived,
  });
  @override
  State<ArkReceiveView> createState() => _ArkReceiveViewState();
}

class _ArkReceiveViewState extends State<ArkReceiveView> {
  final _amount = TextEditingController();

  /// The typed amount, null while it cannot be requested.
  BigInt? _sats;
  late bool _lightning = widget.lightning || _showsInvoice;
  late StreamSubscription<ArkReceiveState> _subscription;
  @override
  void initState() {
    super.initState();
    _subscription = widget.cubit.stream.listen(_changed);
    // Like the app's Receive: the address is there when the screen opens.
    WidgetsBinding.instance.addPostFrameCallback((_) => _requestAddress());
  }

  bool get _showsInvoice => switch (widget.cubit.state) {
    ArkReceiveReady(:final destination) =>
      destination.kind == ArkDestinationKind.bolt11,
    _ => false,
  };

  void _changed(ArkReceiveState state) {
    if (!mounted) return;
    setState(() {});
    if (state case ArkReceiveReceived(:final movement)) {
      widget.onReceived?.call(movement);
      return;
    }
    // An invoice left unfinished held back the address.
    if (state is ArkReceiveEditing && state.failure == null) _requestAddress();
  }

  void _requestAddress() {
    if (!mounted || _lightning || widget.cubit.state is ArkReceiveReady) {
      return;
    }
    unawaited(widget.cubit.request(lightning: false, amount: ''));
  }

  void _select(bool lightning) {
    if (lightning == _lightning) return;
    widget.cubit.edit();
    setState(() => _lightning = lightning);
    if (!lightning) _requestAddress();
  }

  @override
  void didUpdateWidget(ArkReceiveView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cubit != widget.cubit) {
      _subscription.cancel();
      _subscription = widget.cubit.stream.listen(_changed);
      _amount.clear();
      _sats = null;
      _lightning = widget.lightning || _showsInvoice;
      // A new account shows its own address, as when the screen opens.
      WidgetsBinding.instance.addPostFrameCallback((_) => _requestAddress());
    }
  }

  @override
  void dispose() {
    _subscription.cancel();
    _amount.dispose();
    super.dispose();
  }

  BitcoinPrice? get _price =>
      widget.displayData?.account == widget.cubit.account
      ? widget.displayData?.price
      : null;

  ReceiveAmountData _data(Sats amount) => (
    sats: amount.value.toInt(),
    fiat: _price?.fiatValueOf(amount.value),
    fiatCurrencyCode: _price?.currency.code ?? '',
  );

  @override
  Widget build(BuildContext context) {
    final state = widget.cubit.state;
    final destination = state is ArkReceiveReady ? state.destination : null;
    final failure = switch (state) {
      ArkReceiveEditing(:final failure?) =>
        failure.toRequestFailure(context).text(context),
      _ => null,
    };
    return ArkReceivePage(
      lightning: _lightning,
      loading: state is ArkReceiveLoading || state is ArkReceiveReceived,
      onSelect: _select,
      onBack: () => Navigator.pop(context),
      child: !_lightning
          ? _addressPage(context, destination, failure)
          : destination == null
          ? _amountPage(state is ArkReceiveLoading, failure)
          : _invoicePage(context, destination),
    );
  }

  Widget _qrLogo(BuildContext context) =>
      Image(image: BullBrandAssets.mark, color: context.bull.onSurfaceFixed);

  Widget _addressPage(
    BuildContext context,
    ArkReceiveDestination? destination,
    String? failure,
  ) {
    final address = destination?.value ?? '';
    void open() => ReceiveAddressSheet.show(
      context,
      builder: (_) => ReceiveAddressSheet(
        address: address,
        request: address,
        onShare: AddressIdentifierSheet.shareAction(
          context,
          address: address,
          failureMessage: context.loc.unavailable,
        ),
      ),
    );
    return ReceiveQrPage(
      key: const ValueKey('ark-receive-address'),
      isLightning: false,
      qrPayload: address,
      addressText: address,
      address: const SizedBox.shrink(),
      onOpenAddress: open,
      onCopyAddress: () => _copy(address),
      qrLogo: _qrLogo(context),
      addressFailure: failure,
      onRetry: _requestAddress,
    );
  }

  Widget _amountPage(bool loading, String? failure) => ReceiveAmountPage(
    amountInput: ReceiveAmountField(
      controller: _amount,
      readOnly: loading,
      isLiquid: false,
      defaultCurrencyCode: _price?.currency.code,
      currencies: [
        if (_price case final price?)
          (
            code: price.currency.code,
            decimals: price.currency.decimals,
            price: price.fiatAmount,
            priceAt: price.fetchedAt,
          ),
      ],
      onEntryChanged: (entry) {
        final sats = entry.isValid ? entry.sats : null;
        if (entry.isEdit) widget.cubit.edit();
        setState(() => _sats = (sats?.sign ?? 0) > 0 ? sats : null);
      },
    ),
    failure: failure,
    action: loading
        ? ReceiveAmountAction.creatingInvoice
        : ReceiveAmountAction.createInvoice,
    onContinue: loading || _sats == null
        ? null
        : () => widget.cubit.request(lightning: true, amount: '$_sats'),
  );

  Widget _invoicePage(BuildContext context, ArkReceiveDestination destination) {
    final invoice = destination.value;
    final net = destination.net;
    final fee = destination.fee;
    return ReceiveQrPage(
      key: const ValueKey('ark-receive-invoice'),
      isLightning: true,
      qrPayload: invoice,
      addressText: invoice,
      address: const SizedBox.shrink(),
      onOpenAddress: () => ReceiveInvoicePreview.showDetail(
        context,
        data: invoice,
        clipboardText: invoice,
      ),
      onCopyAddress: () => _copy(invoice),
      invoice: net == null || fee == null
          ? null
          : ReceiveInvoiceData(
              amount: _data(Sats(net.value + fee.value)),
              fees: _data(fee),
              net: _data(net),
              note: '',
            ),
      onEditAmount: widget.cubit.edit,
      onShowFees: fee == null
          ? null
          : () => ReceiveFeesSection.show(
              context,
              child: Builder(
                builder: (context) => ReceiveFeesSection(
                  onClose: () => Navigator.of(context).pop(),
                  pending: false,
                  fees: const [],
                  total: _data(fee),
                  referenceKind: ReceiveFeeReferenceKind.transfer,
                  reference: null,
                ),
              ),
            ),
      qrLogo: _qrLogo(context),
    );
  }

  void _copy(String value) {
    Clipboard.setData(ClipboardData(text: value));
    showReceiveCopiedMessage(context);
  }
}

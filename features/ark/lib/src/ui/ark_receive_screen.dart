import 'dart:async';

import 'package:ark/ark.dart' show ArkDestinationKind;
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit, Sats;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import '../domain/ark_display_data_port.dart';
import 'ark_amount.dart';

import '../presentation/ark_l10n.dart';
import '../presentation/ark_receive_cubit.dart';
import '../presentation/ark_failure_l10n.dart';

/// The host replaces the owner for full configuration/context changes.
class ArkReceiveScreen extends StatefulWidget {
  final ArkReceiveCubit cubit;
  final ArkDisplayData? displayData;
  const ArkReceiveScreen({super.key, required this.cubit, this.displayData});
  @override
  State<ArkReceiveScreen> createState() => _ArkReceiveScreenState();
}

class _ArkReceiveScreenState extends State<ArkReceiveScreen> {
  String _amount = '';
  bool _lightning = false;

  /// The invoice amount in sats, as the app's Lightning receive takes it.
  final _amountController = TextEditingController();
  late StreamSubscription<ArkReceiveState> _subscription;
  @override
  void initState() {
    super.initState();
    _subscription = widget.cubit.stream.listen((_) {
      if (mounted) setState(() {});
    });
    // Like the app's Receive: the address is there when the screen opens.
    WidgetsBinding.instance.addPostFrameCallback((_) => _requestAddress());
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
  void didUpdateWidget(ArkReceiveScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cubit != widget.cubit) {
      _subscription.cancel();
      _subscription = widget.cubit.stream.listen((_) {
        if (mounted) setState(() {});
      });
      _amount = '';
      _amountController.clear();
      _lightning = false;
      // A new account shows its own address, as when the screen opens.
      WidgetsBinding.instance.addPostFrameCallback((_) => _requestAddress());
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    _subscription.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.loc;
    final owner = widget.cubit;
    final account = owner.account;
    final state = owner.state;
    final ready = state is ArkReceiveReady ? state : null;
    final destination = ready?.destination;
    return ArkReceiveView(
      data: ArkReceiveData(
        lightning: _lightning,
        loading: state is ArkReceiveLoading,
        destination: destination?.value,
        failure: switch (state) {
          ArkReceiveEditing(:final failure?) => failure.toTranslated(context),
          _ => null,
        },
        destinationLabel: destination?.kind == ArkDestinationKind.bolt11
            ? l10n.receiveInvoiceLabel
            : l10n.receiveAddressLabel,
        qrLabel: destination == null
            ? l10n.unknown
            : _destinationLabel(context, destination.kind),
      ),
      copy: ArkReceiveCopy(
        receive: l10n.receive,
        receiveTabArk: l10n.receiveTabArk,
        receiveTabLightning: l10n.receiveTabLightning,
        amountLabel: l10n.amountLabel,
        unavailable: l10n.unavailable,
        generate: l10n.generate,
      ),
      amountInput: _lightning && destination == null
          ? BullAmountInput(
              canonicalUnit: BitcoinUnit.sats,
              amountController: _amountController,
              framed: true,
              readOnly: state is ArkReceiveLoading,
              amountEquivalent: switch (BigInt.tryParse(_amount)) {
                final sats? when !sats.isNegative => switch (arkFiatText(
                  context,
                  Sats(sats),
                  widget.displayData?.account == account
                      ? widget.displayData?.price
                      : null,
                )) {
                  final fiat? => '~$fiat',
                  null => '',
                },
                _ => '',
              },
              onEntryChanged: (entry) {
                final text = entry.sats?.toString() ?? '';
                if (text == _amount) return;
                widget.cubit.edit();
                setState(() => _amount = text);
              },
            )
          : null,
      facts:
          destination != null &&
              (destination.fee != null ||
                  destination.net != null ||
                  destination.expiresAt != null)
          ? ArkReviewFacts(
              children: [
                if (destination.fee case final fee?)
                  ArkReviewFact(label: l10n.feeInSats, value: fee.toString()),
                if (destination.net case final net?)
                  ArkReviewFact(
                    label: l10n.netInSats,
                    value: net.toString(),
                    detail: switch (arkFiatText(
                      context,
                      net,
                      widget.displayData?.account == account
                          ? widget.displayData?.price
                          : null,
                    )) {
                      final fiat? => '~$fiat',
                      null => null,
                    },
                  ),
                if (destination.expiresAt case final expiry?)
                  ArkReviewFact(
                    label: l10n.invoiceExpires,
                    value: expiry.toLocal().toString(),
                  ),
              ],
            )
          : null,
      onBack: () => Navigator.pop(context),
      onSelect: _select,
      onCopy: _copy,
      onGenerate: state is ArkReceiveLoading || _amount.isEmpty
          ? null
          : () => widget.cubit.request(lightning: true, amount: _amount),
    );
  }

  void _copy(String value) {
    Clipboard.setData(ClipboardData(text: value));
    BullSnackBar.show(context, message: context.loc.copied);
  }

  String _destinationLabel(BuildContext context, ArkDestinationKind kind) {
    final l10n = context.loc;
    return switch (kind) {
      ArkDestinationKind.ark => l10n.arkAddress,
      ArkDestinationKind.bolt11 => l10n.lightningInvoice,
      ArkDestinationKind.bitcoin => l10n.unknown,
    };
  }
}

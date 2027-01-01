import 'dart:async';

import 'package:ark/ark.dart' show ArkDestinationKind;
import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart' show Sats;

import '../ark_amount.dart';
import '../domain/ark_display_data_port.dart';
import '../presentation/ark_failure_l10n.dart';
import '../presentation/ark_receive_cubit.dart';

/// The host replaces the owner for full configuration/context changes.
class ArkReceiveView extends StatefulWidget {
  final ArkReceiveCubit cubit;
  final ArkDisplayData? displayData;
  const ArkReceiveView({super.key, required this.cubit, this.displayData});
  @override
  State<ArkReceiveView> createState() => _ArkReceiveViewState();
}

class _ArkReceiveViewState extends State<ArkReceiveView> {
  String _amount = '';
  bool _lightning = false;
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
  void didUpdateWidget(ArkReceiveView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cubit != widget.cubit) {
      _subscription.cancel();
      _subscription = widget.cubit.stream.listen((_) {
        if (mounted) setState(() {});
      });
      _amount = '';
      _lightning = false;
      // A new account shows its own address, as when the screen opens.
      WidgetsBinding.instance.addPostFrameCallback((_) => _requestAddress());
    }
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final owner = widget.cubit;
    final account = owner.account;
    final state = owner.state;
    final ready = state is ArkReceiveReady ? state : null;
    final destination = ready?.destination;
    final net = destination?.net;
    final failure = switch (state) {
      ArkReceiveEditing(:final failure?) => failure.toRequestFailure(context),
      _ => null,
    };
    return ArkReceivePage(
      data: ArkReceiveData(
        hidden: !arkAmountsVisible(context),
        lightning: _lightning,
        loading: state is ArkReceiveLoading,
        destination: destination?.value,
        destinationKind: switch (destination?.kind) {
          ArkDestinationKind.ark => ArkReceiveDestinationKind.ark,
          ArkDestinationKind.bolt11 => ArkReceiveDestinationKind.lightning,
          ArkDestinationKind.bitcoin => ArkReceiveDestinationKind.unknown,
          null => null,
        },
        failure: failure,
        feeSats: destination?.fee?.value.toInt(),
        netSats: net?.value.toInt(),
        netFiat: net == null
            ? null
            : arkFiat(
                context,
                net,
                widget.displayData?.account == account
                    ? widget.displayData?.price
                    : null,
              ),
        expiresAt: destination?.expiresAt,
      ),
      amountInput: _lightning && destination == null
          ? ArkReceiveAmountField(
              input: _amount,
              readOnly: state is ArkReceiveLoading,
              hasError: failure?.concernsAmount ?? false,
              equivalent: switch (BigInt.tryParse(_amount)) {
                final sats? when !sats.isNegative => arkFiat(
                  context,
                  Sats(sats),
                  widget.displayData?.account == account
                      ? widget.displayData?.price
                      : null,
                ),
                _ => null,
              },
              onAmountChanged: (text) {
                if (text == _amount) return;
                widget.cubit.edit();
                setState(() => _amount = text);
              },
            )
          : null,
      onBack: () => Navigator.pop(context),
      onSelect: _select,
      onGenerate: state is ArkReceiveLoading || _amount.isEmpty
          ? null
          : () => widget.cubit.request(lightning: true, amount: _amount),
    );
  }
}

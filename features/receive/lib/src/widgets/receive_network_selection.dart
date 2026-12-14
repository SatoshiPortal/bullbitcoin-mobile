import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:primitives/primitives.dart' as primitives;
import 'package:receive/src/receive_localizations.dart';
import 'package:receive/receive.dart';
import 'package:receive/src/domain/extensions/wallet_receive_extensions.dart';
import 'package:receive/src/receive_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:bull_ui/pages.dart';

class ReceiveNetworkSelection extends StatefulWidget {
  const ReceiveNetworkSelection({
    super.key,
    this.wallet,
    this.network,
    this.selected,
    this.bitcoinReceiveOff,
    this.onBitcoinReceiveOff,
  });

  final ReceiveWallet? wallet;
  final primitives.Network? network;
  final ReceiveNetworkType? selected;
  final ValueListenable<bool>? bitcoinReceiveOff;
  final void Function(BuildContext)? onBitcoinReceiveOff;

  @override
  State<ReceiveNetworkSelection> createState() =>
      _ReceiveNetworkSelectionState();
}

class _ReceiveNetworkSelectionState extends State<ReceiveNetworkSelection> {
  int _resetCount = 0;
  ReceiveNetworkType? _selected;

  Widget _build(BuildContext context, bool bitcoinReceiveOff) {
    final activeNetwork = widget.network;
    final availableNetworks =
        widget.wallet?.availableReceiveNetworks ??
        [
          if (activeNetwork != null)
            for (final type in ReceiveNetworkType.values)
              if (type.supportsNetwork(activeNetwork)) type,
        ];
    final current = widget.selected ?? _selected;
    final defaultNetwork =
        current != null && availableNetworks.contains(current)
        ? current
        : widget.wallet?.defaultReceiveNetwork ??
              (bitcoinReceiveOff
                  ? availableNetworks
                        .where((t) => t != ReceiveNetworkType.bitcoin)
                        .firstOrNull
                  : null) ??
              ReceiveNetworkType.bitcoin;

    return ReceiveNetworkPage(
      key: ValueKey(_resetCount),
      labels: {for (final type in availableNetworks) _label(context, type)},
      selectedLabel: _label(context, defaultNetwork),
      onSelected: (label) {
        final type = availableNetworks.firstWhere(
          (t) => _label(context, t) == label,
        );
        if (type == ReceiveNetworkType.bitcoin && bitcoinReceiveOff) {
          setState(() => _resetCount++);
          widget.onBitcoinReceiveOff?.call(context);
          return;
        }
        if (widget.selected == null) setState(() => _selected = type);
        // Replace the receive page in place: `go` would rebuild the stack
        // from this location alone and drop the hub under the receiver, so
        // the next system back would leave the app instead of returning home.
        context.replaceNamed(_route(type).name, extra: widget.wallet);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final off = widget.bitcoinReceiveOff;
    return off == null
        ? _build(context, false)
        : ValueListenableBuilder<bool>(
            valueListenable: off,
            builder: (context, isOff, _) => _build(context, isOff),
          );
  }

  static ReceiveRoute _route(ReceiveNetworkType type) {
    return switch (type) {
      ReceiveNetworkType.bitcoin => ReceiveRoute.receiveBitcoin,
      ReceiveNetworkType.lightning => ReceiveRoute.receiveLightning,
      ReceiveNetworkType.liquid => ReceiveRoute.receiveLiquid,
    };
  }

  String _label(BuildContext context, ReceiveNetworkType type) {
    return switch (type) {
      ReceiveNetworkType.bitcoin => context.loc.receiveBitcoin,
      ReceiveNetworkType.lightning => context.loc.receiveLightning,
      ReceiveNetworkType.liquid => context.loc.receiveLiquid,
    };
  }
}

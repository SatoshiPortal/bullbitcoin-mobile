import 'package:primitives/primitives.dart' as primitives;
import 'package:receive/src/ui/receive_localizations.dart';
import 'package:receive/receive.dart';
import 'package:receive/src/domain/extensions/wallet_receive_extensions.dart';
import 'package:receive/src/ui/receive_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:bull_ui/pages.dart';

class ReceiveNetworkSelection extends StatelessWidget {
  const ReceiveNetworkSelection({super.key, this.wallet, this.network});

  final ReceiveWallet? wallet;
  final primitives.Network? network;

  @override
  Widget build(BuildContext context) {
    final activeNetwork = network;
    final availableNetworks =
        wallet?.availableReceiveNetworks ??
        [
          if (activeNetwork != null)
            for (final type in ReceiveNetworkType.values)
              if (type.supportsNetwork(activeNetwork)) type,
        ];
    final defaultNetwork =
        wallet?.defaultReceiveNetwork ?? ReceiveNetworkType.bitcoin;

    return ReceiveNetworkPage(
      labels: {for (final type in availableNetworks) _label(context, type)},
      selectedLabel: _label(context, defaultNetwork),
      onSelected: (label) {
        final type = availableNetworks.firstWhere(
          (t) => _label(context, t) == label,
        );
        // Replace the receive page in place: `go` would rebuild the stack
        // from this location alone and drop the hub under the receiver, so
        // the next system back would leave the app instead of returning home.
        context.replaceNamed(_route(type).name, extra: wallet);
      },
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

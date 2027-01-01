import 'package:primitives/primitives.dart' as primitives;
import 'package:receive/receive.dart';
import 'package:receive/src/domain/extensions/wallet_receive_extensions.dart';
import 'package:receive/src/receive_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:receive_pages/receive_pages.dart'
    show ReceiveNetworkMethod, ReceiveNetworkPage;

class ReceiveNetworkSelection extends StatelessWidget {
  const ReceiveNetworkSelection({
    super.key,
    this.wallet,
    this.network,
    this.openArkLightning,
  });

  final ReceiveWallet? wallet;
  final primitives.Network? network;

  /// Receives a Lightning payment in Ark; false when it belongs in Liquid.
  final Future<bool> Function(BuildContext)? openArkLightning;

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

    // Receive opened from one wallet stays with that wallet.
    final openArk = wallet == null ? openArkLightning : null;
    return ReceiveNetworkPage(
      openElsewhere: openArk == null
          ? null
          : (method) async =>
                method == ReceiveNetworkMethod.lightning &&
                await openArk(context),
      methods: {for (final type in availableNetworks) _method(type)},
      selected: _method(defaultNetwork),
      onSelected: (method) => switch (method) {
        ReceiveNetworkMethod.bitcoin => _openBitcoin(context, wallet),
        ReceiveNetworkMethod.lightning => _openLightning(context, wallet),
        ReceiveNetworkMethod.liquid => _openLiquid(context, wallet),
      },
    );
  }

  // Replace the receive page in place: `go` would rebuild the stack from this
  // location alone and drop the hub under the receiver, so the next system
  // back would leave the app instead of returning home. Each network has its
  // own call so the atlas can bind its link to a single route.
  static void _openBitcoin(BuildContext context, ReceiveWallet? wallet) =>
      context.replaceNamed(ReceiveRoute.receiveBitcoin.name, extra: wallet);

  static void _openLightning(BuildContext context, ReceiveWallet? wallet) =>
      context.replaceNamed(ReceiveRoute.receiveLightning.name, extra: wallet);

  static void _openLiquid(BuildContext context, ReceiveWallet? wallet) =>
      context.replaceNamed(ReceiveRoute.receiveLiquid.name, extra: wallet);

  static ReceiveNetworkMethod _method(ReceiveNetworkType type) {
    return switch (type) {
      ReceiveNetworkType.bitcoin => ReceiveNetworkMethod.bitcoin,
      ReceiveNetworkType.lightning => ReceiveNetworkMethod.lightning,
      ReceiveNetworkType.liquid => ReceiveNetworkMethod.liquid,
    };
  }
}

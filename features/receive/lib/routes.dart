import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'src/domain/extensions/wallet_receive_extensions.dart';
import 'src/domain/enums/receive_network_type.dart';
import 'src/domain/receive_wallet.dart';
import 'src/receive_router.dart';

abstract final class ReceiveNavigation {
  static Future<T?> open<T extends Object?>(
    BuildContext context, {
    ReceiveWallet? wallet,
  }) async {
    var mode = wallet?.defaultReceiveNetwork ?? ReceiveNetworkType.bitcoin;
    final policy = wallet == null ? ReceiveRouter.openingPolicy(context) : null;
    if (policy?.off?.value == true) {
      final network = await policy?.readNetwork?.call();
      if (!context.mounted) return null;
      final fallback = network == null
          ? null
          : const [
              ReceiveNetworkType.lightning,
              ReceiveNetworkType.liquid,
            ].where((t) => t.supportsNetwork(network)).firstOrNull;
      if (fallback == null) {
        policy?.onOff?.call(context);
        return null;
      }
      mode = fallback;
    }
    final route = switch (mode) {
      ReceiveNetworkType.bitcoin => ReceiveRoute.receiveBitcoin,
      ReceiveNetworkType.lightning => ReceiveRoute.receiveLightning,
      ReceiveNetworkType.liquid => ReceiveRoute.receiveLiquid,
    };
    return context.pushNamed<T>(route.name, extra: wallet);
  }
}

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:primitives/primitives.dart' show Outpoint, SendRouteArgs;
import 'package:sync/sync.dart' show WalletKey;

enum SendRoute {
  send('/send');

  const SendRoute(this.path);

  final String path;
}

abstract final class SendNavigation {
  static Future<void> open(BuildContext context, {WalletKey? wallet}) =>
      context.pushNamed<void>(
        SendRoute.send.name,
        extra: SendRouteArgs<WalletKey>(wallet: wallet),
      );

  static Future<void> openSilent(BuildContext context) =>
      context.pushNamed<void>(
        SendRoute.send.name,
        extra: const SendRouteArgs<WalletKey>.sp(),
      );

  static Future<void> openSelected(
    BuildContext context,
    WalletKey wallet,
    Set<Outpoint> outpoints,
  ) => context.pushNamed<void>(
    SendRoute.send.name,
    extra: SendRouteArgs<WalletKey>.selected(
      wallet: wallet,
      outpoints: outpoints,
    ),
  );

  static Future<void> openSweep(
    BuildContext context,
    WalletKey wallet,
    Set<Outpoint> outpoints,
  ) => context.pushNamed<void>(
    SendRoute.send.name,
    extra: SendRouteArgs<WalletKey>.sweep(wallet: wallet, outpoints: outpoints),
  );
}

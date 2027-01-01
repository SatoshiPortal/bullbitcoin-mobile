import 'package:bip21_uri/bip21_uri.dart';
import 'package:exchange/exchange.dart' show ExchangeEnvironment;
import 'package:primitives/primitives.dart' show AssetConstants;

/// The Liquid asset the exchange pays out and takes in.
abstract final class ExchangeLiquidAsset {
  /// The L-BTC asset id of the network an order was placed on, or null on
  /// regtest, where each chain has its own.
  static String? idFor({required ExchangeEnvironment environment}) =>
      switch (environment) {
        ExchangeEnvironment.mainnet => AssetConstants.lbtcMainnet,
        ExchangeEnvironment.testnet => AssetConstants.lbtcTestnet,
        ExchangeEnvironment.regtest => null,
      };

  /// The payment link a wallet pays a Liquid payin of [amountBtc] to
  /// [address] with, carrying the L-BTC asset id of the order's network.
  /// Without an asset id it is the address alone, as when receiving.
  static String paymentUri({
    required String address,
    required double amountBtc,
    required ExchangeEnvironment environment,
  }) => switch (idFor(environment: environment)) {
    null => address,
    final assetId => Bip21Uri(
      scheme: 'liquidnetwork',
      address: address,
      amount: amountBtc,
      options: {'assetid': assetId},
    ).toString(),
  };
}

import 'package:bull_logger/bull_logger.dart';
import 'package:bull_exchange/src/sell/domain/sell_max_amount.dart';
import 'package:bull_exchange/src/sell/presentation/sell_flow.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart' show PayinFromAppWallet;
import 'package:fees/fees.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:sync/sync.dart' show Coin;

/// The wallets a sale of [environment] can pay in from: the Bitcoin and
/// Liquid wallets this device signs for. Null when they can't be listed.
Future<List<SellWallet>?> Function() sellWalletsOf({
  required WalletInventory inventory,
  required ExchangeEnvironment environment,
}) => () async {
  final listed = <SellWallet>[];
  for (final network in <Network>[
    BitcoinNetwork.fromName(environment.name),
    LiquidNetwork.fromName(environment.name),
  ]) {
    switch (await inventory.walletsForNetwork(network)) {
      case Ok(:final value):
        for (final wallet in value.wallets) {
          if (wallet.network != network) continue;
          if (wallet.signer != WalletSigner.local) continue;
          listed.add(
            SellWallet(
              walletId: wallet.id,
              rail: network is LiquidNetwork
                  ? BtcNetwork.liquid
                  : BtcNetwork.bitcoin,
              label: wallet.label,
              isDefault: wallet.isDefault,
            ),
          );
        }
      case Err():
        return null;
    }
  }
  return listed;
};

/// What [PayinFromAppWallet] can sell now, in sats: its unfrozen coins less
/// a fee reserve at the network's fastest rate (`sellMaxSat`). Read when Max
/// is pressed, so it follows the wallet's latest sync. Null when the wallet,
/// its coins or the fee rate can't be read, or nothing is left.
Future<int?> Function(PayinFromAppWallet source) sellMaxOf({
  required WalletInventory inventory,
  required Future<List<Coin>?> Function(String walletId) coins,
  required Fees fees,
}) => (source) async {
  final WalletRegistration wallet;
  switch (await inventory.readWallet(source.walletId)) {
    case Ok(:final value) when value.signer == WalletSigner.local:
      wallet = value;
    case Ok() || Err():
      log.warning('Sell max unavailable: wallet unreadable');
      return null;
  }
  final satPerVbyte = switch (await fees.estimate(wallet.network)) {
    Ok(value: FeeOptions(fastest: RelativeFee(:final satPerKwu))) =>
      satPerKwu / 250.0,
    // An absolute estimate has no rate to size the reserve with.
    Ok() || Err() => null,
  };
  if (satPerVbyte == null) {
    log.warning('Sell max unavailable: fee rate unavailable');
    return null;
  }
  final unspent = await coins(wallet.id);
  if (unspent == null) {
    log.warning('Sell max unavailable: coins unreadable');
    return null;
  }
  final max = sellMaxSat(
    spendable: [
      for (final coin in unspent)
        if (!coin.frozen) coin.amountSat,
    ],
    rail: source.rail,
    scriptType: wallet.scriptType,
    satPerVbyte: satPerVbyte,
  );
  if (max == null) log.warning('Sell max unavailable: fee reserve exceeds');
  return max;
};

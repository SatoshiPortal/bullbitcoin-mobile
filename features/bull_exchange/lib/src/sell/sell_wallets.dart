import 'package:bull_logger/bull_logger.dart';
import 'package:bull_exchange/src/sell/domain/sell_max_amount.dart';
import 'package:bull_exchange/src/sell/domain/sell_wallet_funds.dart';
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

/// What [PayinFromAppWallet] holds for a sale, read when Continue is
/// pressed: its unfrozen coins, and those less a fee reserve at the
/// network's fastest rate (`sellMaxSat`). [SellWalletUnreadable] only when
/// the wallet or its coins can't be read: never an empty balance. Without a
/// fee rate the balance is still known, with no max.
Future<SellWalletFunds> Function(PayinFromAppWallet source) sellFundsOf({
  required WalletInventory inventory,
  required Future<List<Coin>?> Function(String walletId) coins,
  required Fees fees,
}) => (source) async {
  final WalletRegistration wallet;
  switch (await inventory.readWallet(source.walletId)) {
    case Ok(:final value) when value.signer == WalletSigner.local:
      wallet = value;
    case Ok() || Err():
      log.warning('Sell funds unavailable: wallet unreadable');
      return const SellWalletUnreadable();
  }
  final unspent = await coins(wallet.id);
  if (unspent == null) {
    log.warning('Sell funds unavailable: coins unreadable');
    return const SellWalletUnreadable();
  }
  final spendable = [
    for (final coin in unspent)
      if (!coin.frozen) coin.amountSat,
  ];
  final balanceSats = spendable
      .fold(BigInt.zero, (sum, sats) => sum + sats)
      .toInt();
  final satPerVbyte = switch (await fees.estimate(wallet.network)) {
    Ok(value: FeeOptions(fastest: RelativeFee(:final satPerKwu))) =>
      satPerKwu / 250.0,
    // An absolute estimate has no rate to size the reserve with.
    Ok() || Err() => null,
  };
  if (satPerVbyte == null) {
    log.warning('Sell max unavailable: fee rate unavailable');
    return SellWalletBalance(balanceSats: balanceSats, maxSats: null);
  }
  return SellWalletBalance(
    balanceSats: balanceSats,
    maxSats: sellMaxSat(
      spendable: spendable,
      rail: source.rail,
      scriptType: wallet.scriptType,
      satPerVbyte: satPerVbyte,
    ),
  );
};

/// What [PayinFromAppWallet] can sell now, in sats, from [funds]: read when
/// Max is pressed, so it follows the wallet's latest sync. Null when the
/// wallet can't be read or the reserve leaves nothing.
Future<int?> Function(PayinFromAppWallet source) sellMaxOf(
  Future<SellWalletFunds> Function(PayinFromAppWallet source) funds,
) => (source) async {
  final max = switch (await funds(source)) {
    SellWalletBalance(:final maxSats) => maxSats,
    SellWalletUnreadable() => null,
  };
  if (max == null) log.warning('Sell max unavailable');
  return max;
};

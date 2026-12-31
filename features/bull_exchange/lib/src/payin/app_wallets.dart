import 'package:bull_logger/bull_logger.dart';
import 'package:bull_exchange/src/payin/app_wallet_max.dart';
import 'package:bull_exchange/src/payin/app_wallet_funds.dart';
import 'package:bull_exchange/src/payin/app_wallet.dart';
import 'package:bull_exchange/src/payin/payin_funds.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart' show PayinFromAppWallet;
import 'package:fees/fees.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:sync/sync.dart' show Coin;

/// The wallets an order of [environment] can be paid from: the Bitcoin and
/// Liquid wallets this device signs for, each with its unfrozen balance.
/// Null when they can't be listed.
Future<List<AppWallet>?> Function() appWalletsOf({
  required WalletInventory inventory,
  required ExchangeEnvironment environment,
  required Future<List<Coin>?> Function(String walletId) coins,
}) => () async {
  final listed = <Future<AppWallet>>[];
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
            _balanceOf(coins, wallet.id).then(
              (balanceSats) => AppWallet(
                walletId: wallet.id,
                rail: network is LiquidNetwork
                    ? BtcNetwork.liquid
                    : BtcNetwork.bitcoin,
                label: wallet.label,
                isDefault: wallet.isDefault,
                balanceSats: balanceSats,
              ),
            ),
          );
        }
      case Err():
        return null;
    }
  }
  return Future.wait(listed);
};

/// A wallet's unfrozen balance, in sats. Null when its coins can't be read
/// in time: the wallets are listed without it.
Future<int?> _balanceOf(
  Future<List<Coin>?> Function(String walletId) coins,
  String walletId,
) async {
  final unspent = await coins(walletId)
      .timeout(payinFundsTimeout, onTimeout: () => null);
  if (unspent == null) {
    log.warning('Payin wallet balance unreadable');
    return null;
  }
  return _sum(_unfrozen(unspent));
}

/// What [PayinFromAppWallet] holds for an order, read when Continue is
/// pressed: its unfrozen coins, and those less a fee reserve at the
/// network's fastest rate (`appWalletMaxSat`). [AppWalletUnreadable] only when
/// the wallet or its coins can't be read: never an empty balance. Without a
/// fee rate the balance is still known, with no max.
Future<AppWalletFunds> Function(PayinFromAppWallet source) appWalletFundsOf({
  required WalletInventory inventory,
  required Future<List<Coin>?> Function(String walletId) coins,
  required Fees fees,
}) => (source) async {
  final WalletRegistration wallet;
  switch (await inventory.readWallet(source.walletId)) {
    case Ok(:final value) when value.signer == WalletSigner.local:
      wallet = value;
    case Ok() || Err():
      log.warning('Payin funds unavailable: wallet unreadable');
      return const AppWalletUnreadable();
  }
  final unspent = await coins(wallet.id);
  if (unspent == null) {
    log.warning('Payin funds unavailable: coins unreadable');
    return const AppWalletUnreadable();
  }
  final spendable = _unfrozen(unspent);
  final balanceSats = _sum(spendable);
  final satPerVbyte = switch (await fees.estimate(wallet.network)) {
    Ok(value: FeeOptions(fastest: RelativeFee(:final satPerKwu))) =>
      satPerKwu / 250.0,
    // An absolute estimate has no rate to size the reserve with.
    Ok() || Err() => null,
  };
  if (satPerVbyte == null) {
    log.warning('Payin max unavailable: fee rate unavailable');
    return AppWalletBalance(balanceSats: balanceSats, maxSats: null);
  }
  return AppWalletBalance(
    balanceSats: balanceSats,
    maxSats: appWalletMaxSat(
      spendable: spendable,
      rail: source.rail,
      scriptType: wallet.scriptType,
      satPerVbyte: satPerVbyte,
    ),
  );
};

List<BigInt> _unfrozen(List<Coin> coins) => [
  for (final coin in coins)
    if (!coin.frozen) coin.amountSat,
];

int _sum(List<BigInt> sats) =>
    sats.fold(BigInt.zero, (sum, coin) => sum + coin).toInt();

/// What [PayinFromAppWallet] can sell now, in sats, from [funds]: read when
/// Max is pressed, so it follows the wallet's latest sync. Null when the
/// wallet can't be read or the reserve leaves nothing.
Future<int?> Function(PayinFromAppWallet source) appWalletMaxOf(
  Future<AppWalletFunds> Function(PayinFromAppWallet source) funds,
) => (source) async {
  final max = switch (await funds(source)) {
    AppWalletBalance(:final maxSats) => maxSats,
    AppWalletUnreadable() => null,
  };
  if (max == null) log.warning('Sell max unavailable');
  return max;
};

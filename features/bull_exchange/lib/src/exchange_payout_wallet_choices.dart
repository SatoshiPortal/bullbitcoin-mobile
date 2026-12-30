import 'package:exchange/exchange.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';

import 'buy/presentation/buy_flow.dart' show BuyPayoutWallet;
import 'exchange_payout_wallets.dart';

/// An app wallet offered for a payout, with the registration its receive address is read from.
typedef ExchangePayoutWalletChoice = ({
  BuyPayoutWallet wallet,
  WalletRegistration registration,
});

/// The app's Bitcoin wallets, then its Liquid ones, that Buy and the recurring buy can pay out to. Null when a list can't be read.
Future<List<ExchangePayoutWalletChoice>?> listExchangePayoutWallets(
  ExchangePayoutWallets payouts,
  ExchangeEnvironment environment,
) async {
  final choices = <ExchangePayoutWalletChoice>[];
  for (final network in <Network>[
    BitcoinNetwork.fromName(environment.name),
    LiquidNetwork.fromName(environment.name),
  ]) {
    switch (await payouts.walletsForNetwork(network)) {
      case Ok(:final value):
        for (final wallet in value.wallets) {
          if (wallet.network != network) continue;
          choices.add((
            wallet: BuyPayoutWallet(
              walletId: wallet.id,
              rail: network is LiquidNetwork
                  ? BtcNetwork.liquid
                  : BtcNetwork.bitcoin,
              label: wallet.label,
              isDefault: wallet.isDefault,
              canPayjoin:
                  network is BitcoinNetwork &&
                  wallet.signer == WalletSigner.local,
            ),
            registration: wallet,
          ));
        }
      case Err():
        return null;
    }
  }
  return choices;
}

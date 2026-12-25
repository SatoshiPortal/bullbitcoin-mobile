import 'package:bull_ui/bull_ui.dart' show BuildContext, Widget;
import 'package:primitives/primitives.dart';

import 'domain/ark_autoswap_settings.dart';
import 'domain/ark_display_data_port.dart';
import 'domain/ark_failure.dart';

/// The app's composition root supplies optional wallet operations, a confirmation icon, and navigation.
final class ArkAppServices {
  /// A fresh unused receive address of [walletId], for an exit's funds.
  final Future<Result<String, ArkFailure>> Function(String walletId)?
  nextReceiveAddress;

  /// Sends [amount] from [walletId] to [address], as the wallet's own sends
  /// do; the txid. Pays an emergency exit's fees into the reserve.
  final Future<Result<String, ArkFailure>> Function(
    String walletId,
    String address,
    Sats amount,
  )?
  send;

  /// Labels an [address] of [walletId], or the transaction [transactionId] that pays it, as an Ark expiry payout.
  final Future<Result<void, ArkFailure>> Function(
    String walletId, {
    String? address,
    String? transactionId,
  })?
  labelExpiryPayout;

  /// As [labelExpiryPayout], for an Ark autoswap.
  final Future<Result<void, ArkFailure>> Function(
    String walletId, {
    String? address,
    String? transactionId,
  })?
  labelAutoswap;

  /// The user's Bitcoin wallets an autoswap may go to.
  final Future<Result<List<ArkAutoswapWallet>, ArkFailure>> Function()?
  bitcoinWallets;

  /// How the wallet list names [walletId], for reviews.
  final Future<ArkSourceWalletName?> Function(String walletId)? walletName;

  /// The arrow the app's send confirmation shows.
  final Widget? confirmIcon;

  /// Returns to the app's home after a finished flow.
  final void Function(BuildContext context)? onHome;

  const ArkAppServices({
    this.nextReceiveAddress,
    this.send,
    this.labelExpiryPayout,
    this.labelAutoswap,
    this.bitcoinWallets,
    this.walletName,
    this.confirmIcon,
    this.onHome,
  });
}

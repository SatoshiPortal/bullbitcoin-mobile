import 'package:ark/ark.dart' show ArkAccountId;
import 'package:bull_ui/bull_ui.dart' show BuildContext, Widget;
import 'package:primitives/primitives.dart';

import 'domain/ark_autoswap_settings.dart';
import 'domain/ark_display_data_port.dart';
import 'domain/ark_exit_fee_port.dart';
import 'domain/ark_failure.dart';

/// The app's composition root supplies optional wallet operations, a confirmation icon, and navigation.
final class ArkAppServices {
  /// A fresh unused receive address of [walletId], for an exit's funds.
  final Future<Result<String, ArkFailure>> Function(String walletId)?
  nextReceiveAddress;

  /// Pays emergency exits' fees from the wallet the given lookup names.
  final ArkExitFeePort Function(
    Future<Result<String, ArkFailure>> Function(ArkAccountId account)
    sourceWallet,
  )?
  exitFees;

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

  /// As [labelExpiryPayout], for the transaction that claims an emergency exit's funds.
  final Future<Result<void, ArkFailure>> Function(
    String walletId, {
    String? address,
    String? transactionId,
  })?
  labelExit;

  /// The user's Bitcoin wallets an autoswap may go to.
  final Future<Result<List<ArkAutoswapWallet>, ArkFailure>> Function()?
  bitcoinWallets;

  /// How the wallet list names [walletId], for reviews.
  final Future<ArkSourceWalletName?> Function(String walletId)? walletName;

  /// The arrow the app's send confirmation shows.
  final Widget? confirmIcon;

  /// Returns to the app's home after a finished flow.
  final void Function(BuildContext context)? onHome;

  /// Opens the app's transfer form, where a Board starts.
  final void Function(BuildContext context)? onBoard;

  const ArkAppServices({
    this.nextReceiveAddress,
    this.exitFees,
    this.labelExpiryPayout,
    this.labelAutoswap,
    this.labelExit,
    this.bitcoinWallets,
    this.walletName,
    this.confirmIcon,
    this.onHome,
    this.onBoard,
  });
}

import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show LiquidNetwork, Network;
import 'package:secrets/secrets.dart' show WalletSigner;

import '../../domain/overview_detail_controller.dart';

/// Builds the shared detail card from Overview's selected wallet.
///
/// The host supplies artwork and owner-specific slots. The page receives only
/// resolved display data, and the fiat slot uses the same amount as the card.
WalletDetailBalanceCard overviewDetailBalanceCard({
  required OverviewDetailWallet wallet,
  required ImageProvider<Object> bitcoinBackground,
  required ImageProvider<Object> liquidBackground,
  required Widget Function(int balanceSat) fiatBalance,
  Widget? eyeToggle,
  Widget? syncingIndicator,
}) => buildDetailBalanceCard(
  network: wallet.key.network,
  signer: wallet.signer,
  balanceSat: wallet.balanceSat,
  bitcoinBackground: bitcoinBackground,
  liquidBackground: liquidBackground,
  fiatBalance: fiatBalance,
  eyeToggle: eyeToggle,
  syncingIndicator: syncingIndicator,
);

WalletDetailBalanceCard buildDetailBalanceCard({
  required Network network,
  required WalletSigner signer,
  required BigInt? balanceSat,
  required ImageProvider<Object> bitcoinBackground,
  required ImageProvider<Object> liquidBackground,
  required Widget Function(int balanceSat) fiatBalance,
  Widget? eyeToggle,
  Widget? syncingIndicator,
}) {
  final isLiquid = network is LiquidNetwork;
  // The detail page does not mount this card until a balance is readable.
  final displaySat = balanceSat?.toInt() ?? 0;
  return WalletDetailBalanceCard(
    background: isLiquid ? liquidBackground : bitcoinBackground,
    isLiquid: isLiquid,
    signsLocally: signer == WalletSigner.local,
    watchOnly: signer == WalletSigner.none,
    balanceText: WalletDetailBalanceAmount(balanceSat: displaySat),
    eyeToggle: eyeToggle,
    fiatBalance: fiatBalance(displaySat),
    syncingIndicator: syncingIndicator,
  );
}

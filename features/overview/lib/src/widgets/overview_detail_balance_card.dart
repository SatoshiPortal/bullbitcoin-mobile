import 'package:overview_pages/overview_pages.dart'
    show WalletDetailBalanceAmount, WalletDetailBalanceCard;
import 'package:material_ui/material_ui.dart';
import 'package:secrets/secrets.dart' show WalletSigner;

import '../domain/overview_detail_controller.dart';

/// Builds the shared detail card from Overview's selected wallet.
///
/// The host supplies localized identities and owner-specific slots. The page receives only
/// resolved display data, and the fiat slot uses the same amount as the card.
WalletDetailBalanceCard overviewDetailBalanceCard({
  required OverviewDetailWallet wallet,
  required Widget Function(int balanceSat) fiatBalance,
  required String watchOnlyLabel,
  required String watchSignerLabel,
}) => buildDetailBalanceCard(
  signer: wallet.signer,
  balanceSat: wallet.balanceSat,
  fiatBalance: fiatBalance,
  watchOnlyLabel: watchOnlyLabel,
  watchSignerLabel: watchSignerLabel,
);

WalletDetailBalanceCard buildDetailBalanceCard({
  required WalletSigner signer,
  required BigInt? balanceSat,
  required Widget Function(int balanceSat) fiatBalance,
  required String watchOnlyLabel,
  required String watchSignerLabel,
}) {
  final displaySat = balanceSat?.toInt() ?? 0;
  return WalletDetailBalanceCard(
    identityLabel: switch (signer) {
      WalletSigner.none => watchOnlyLabel,
      WalletSigner.remote => watchSignerLabel,
      WalletSigner.local => null,
    },
    balanceText: WalletDetailBalanceAmount(balanceSat: displaySat),
    fiatBalance: fiatBalance(displaySat),
  );
}

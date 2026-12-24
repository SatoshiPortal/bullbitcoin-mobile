import 'package:material_ui/material_ui.dart';

import 'package:overview_pages/overview_pages.dart'
    show WalletDetailBalanceAmount, WalletDetailBalanceCard;

/// Displays the Silent route's already observed balance. The route owner
/// supplies the fiat presentation.
class SilentWalletBalance extends StatelessWidget {
  final int balanceSat;
  final Widget fiatBalance;

  const SilentWalletBalance({
    super.key,
    required this.balanceSat,
    required this.fiatBalance,
  });

  @override
  Widget build(BuildContext context) => WalletDetailBalanceCard(
    balanceText: WalletDetailBalanceAmount(balanceSat: balanceSat),
    fiatBalance: fiatBalance,
  );
}

import 'package:material_ui/material_ui.dart';

import '../../overview/wallet_detail_balance_amount.dart';
import '../../overview/wallet_detail_balance_card.dart'
    show WalletDetailBalanceCard;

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
  Widget build(BuildContext context) => WalletDetailBalanceCard.fieldManual(
    balanceText: WalletDetailBalanceAmount(
      balanceSat: balanceSat,
      fieldManual: true,
    ),
    fiatBalance: fiatBalance,
  );
}

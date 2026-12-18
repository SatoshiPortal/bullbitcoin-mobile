import 'package:bull_ui/bull_ui.dart';

import 'wallet_detail_scaffold.dart';

class WalletDetailBalanceCard extends StatelessWidget {
  final Widget balanceText;
  final Widget fiatBalance;
  final String? identityLabel;

  const WalletDetailBalanceCard({
    super.key,
    required this.balanceText,
    required this.fiatBalance,
    this.identityLabel,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      walletDetailInset,
      0,
      walletDetailInset,
      10,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (identityLabel case final identity?)
          Text(
            identity,
            style: context.bullType.caption.copyWith(
              color: context.bull.walletHeroMuted,
            ),
          ),
        const Gap(6),
        balanceText,
        fiatBalance,
      ],
    ),
  );
}

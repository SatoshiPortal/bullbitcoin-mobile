import 'package:bull_ui/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:bull_ui/bull_ui.dart' show BullShapesX, Gap;

class WalletDetailBalanceCard extends StatelessWidget {
  const WalletDetailBalanceCard({
    super.key,
    required this.isLiquid,
    required this.signsLocally,
    required this.watchOnly,
    required this.background,
    required this.balanceText,
    required this.fiatBalance,
    this.eyeToggle,
    this.syncingIndicator,
  });

  const WalletDetailBalanceCard.localBitcoin({
    super.key,
    required this.background,
    required this.balanceText,
    required this.fiatBalance,
    this.eyeToggle,
    this.syncingIndicator,
  }) : isLiquid = false,
       signsLocally = true,
       watchOnly = false;

  final ImageProvider<Object> background;
  final bool isLiquid;
  final bool signsLocally;
  final bool watchOnly;
  final Widget balanceText;
  final Widget fiatBalance;
  final Widget? eyeToggle;
  final Widget? syncingIndicator;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 185,
      decoration: BoxDecoration(
        image: DecorationImage(
          image: background,
          fit: .cover,
          colorFilter: watchOnly
              ? ColorFilter.mode(context.theme.secondaryHeaderColor, .color)
              : null,
        ),
        border: Border(
          bottom: BorderSide(
            color: isLiquid && signsLocally
                ? context.appColors.tertiary
                : !isLiquid && signsLocally
                ? context.appColors.onTertiary
                : context.appColors.secondary,
            width: 9,
          ),
        ),
        borderRadius: BorderRadius.circular(context.bullShapes.card),
      ),
      child: Stack(
        children: [
          ?syncingIndicator,
          Center(
            child: Column(
              mainAxisSize: .min,
              mainAxisAlignment: .center,
              children: [
                Row(
                  mainAxisAlignment: .center,
                  children: [
                    if (eyeToggle != null) const Gap(16),
                    // A long balance and the unit control must not push the eye
                    // toggle out of the card: the amount shrinks to fit instead.
                    Flexible(
                      child: FittedBox(fit: .scaleDown, child: balanceText),
                    ),
                    if (eyeToggle case final toggle?) ...[const Gap(7), toggle],
                  ],
                ),
                const Gap(12),
                fiatBalance,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

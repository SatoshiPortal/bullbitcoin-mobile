import 'package:bull_ui/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:bull_ui/bull_ui.dart' show BullShapesX, Gap;
import 'package:bull_ui/bull_ui.dart' show BullThemeX, BullTypographyX;

import 'wallet_detail_scaffold.dart';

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
  }) : _fieldManual = false,
       identityLabel = null;

  const WalletDetailBalanceCard.localBitcoin({
    super.key,
    required this.background,
    required this.balanceText,
    required this.fiatBalance,
    this.eyeToggle,
    this.syncingIndicator,
  }) : isLiquid = false,
       signsLocally = true,
       watchOnly = false,
       _fieldManual = false,
       identityLabel = null;

  const WalletDetailBalanceCard.fieldManual({
    super.key,
    required this.balanceText,
    required this.fiatBalance,
    this.identityLabel,
  }) : _fieldManual = true,
       background = null,
       isLiquid = false,
       signsLocally = false,
       watchOnly = false,
       eyeToggle = null,
       syncingIndicator = null;

  final ImageProvider<Object>? background;
  final bool isLiquid;
  final bool signsLocally;
  final bool watchOnly;
  final Widget balanceText;
  final Widget fiatBalance;
  final Widget? eyeToggle;
  final Widget? syncingIndicator;
  final bool _fieldManual;
  final String? identityLabel;

  @override
  Widget build(BuildContext context) {
    if (_fieldManual) {
      return Padding(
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
                  color: Color.lerp(
                    context.bull.onSurfaceInkMuted,
                    context.bull.onPrimary,
                    .58,
                  ),
                ),
              ),
            const Gap(6),
            balanceText,
            fiatBalance,
          ],
        ),
      );
    }
    final artwork = background;
    return Container(
      height: 185,
      decoration: BoxDecoration(
        image: artwork == null
            ? null
            : DecorationImage(
                image: artwork,
                fit: .cover,
                colorFilter: watchOnly
                    ? ColorFilter.mode(
                        context.theme.secondaryHeaderColor,
                        .color,
                      )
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

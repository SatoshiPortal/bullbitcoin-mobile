import 'package:bull_ui/bull_ui.dart'
    show BullShortcutBar, BullShimmerBox, BullSpacing, Gap;
import 'package:material_ui/material_ui.dart';

import 'home_hero_backdrop.dart';
import 'wallet_detail_balance_amount.dart';

class WalletHomeTopSection extends StatelessWidget {
  const WalletHomeTopSection({
    super.key,
    required this.actions,
    required this.totalSat,
    required this.isLoading,
    required this.hideAmounts,
    this.fiat,
  });

  final Widget actions;
  final int? totalSat;
  final bool isLoading;
  final bool? hideAmounts;
  final Widget? fiat;

  /// Minimum height of the dark area behind the balance.
  static const double _balanceAreaHeight = 208;

  /// Distance from the top of the dark area down to the balance.
  static const double _balanceTopSpacing = 112;

  /// Backdrop kept visible between the balance and the shortcuts card.
  static const double _actionsTopSpacing = 25;

  /// How far the shortcuts card hangs below the background: half of it
  /// straddles the bottom edge, while the balance above is never covered.
  static double _actionsOverhang(BuildContext context) =>
      BullShortcutBar.heightOf(context) / 2;

  /// Minimum height of the background image; anything painted behind this
  /// section must stay within it.
  static double minBackgroundHeight(BuildContext context) =>
      _balanceAreaHeight + _actionsTopSpacing + _actionsOverhang(context);

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          bottom: _actionsOverhang(context),
          child: const HomeHeroBackdrop(),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _balanceAreaHeight),
              child: _amounts(),
            ),
            const SizedBox(height: _actionsTopSpacing),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13.0),
              child: actions,
            ),
          ],
        ),
      ],
    );
  }

  Widget _amounts() {
    final total = totalSat;
    return SizedBox(
      width: double.infinity,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: BullSpacing.page),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Gap(_balanceTopSpacing),
            if (isLoading || hideAmounts == null || total == null)
              // A balance still being produced is loading, never a failure: the
              // header does not report errors, the home warnings do.
              const BullShimmerBox(
                width: 200,
                height: 40,
                padding: EdgeInsets.zero,
                margin: EdgeInsets.zero,
              )
            else
              WalletDetailBalanceAmount(
                balanceSat: total,
                forceHideAmounts: hideAmounts == true,
              ),
            if (fiat case final quote?) ...[const Gap(4), quote],
          ],
        ),
      ),
    );
  }
}

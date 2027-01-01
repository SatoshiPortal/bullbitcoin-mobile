import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/coins_localizations.dart';
import 'coins_fiat_line.dart';
import 'coins_page.dart';

/// The two-stat summary bar at the top of the Coins list (§14):
/// left = total coins count + total amount; right = frozen amount + spendable.
/// The frozen stat turns info-blue when any coin is frozen.
class CoinsSummaryBar extends StatelessWidget {
  const CoinsSummaryBar({
    super.key,
    required this.data,
    required this.display,
    required this.fiat,
  });

  final CoinsSummaryData data;
  final CoinsAmountDisplay display;
  final CoinsFiatRate? fiat;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final loc = CoinsLocalizations.of(context);
    return Container(
      decoration: BoxDecoration(
        color: colors.background,
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                BullStatTile(
                  label: loc.coinsSummaryCoinsCount(data.coinCount),
                  valueWidget: coinsAmountValue(data.totalSat, display),
                ),
                if (!display.hideAmounts)
                  CoinsFiatLine(
                    sats: data.totalSat,
                    rate: fiat,
                    summary: true,
                    hidden: false,
                  ),
              ],
            ),
          ),
          Container(
            width: 1,
            height: 36,
            margin: const EdgeInsets.symmetric(horizontal: 16),
            color: colors.outlineVariant,
          ),
          Expanded(
            child: BullStatTile(
              label: loc.coinsFrozen,
              value: data.hasFrozen ? null : '—',
              valueWidget: data.hasFrozen
                  ? coinsAmountValue(data.frozenSat, display)
                  : null,
              sub: data.hasFrozen
                  ? '${coinsAmountText(data.totalSat - data.frozenSat, display)} ${loc.coinsSpendable.toLowerCase()}'
                  : loc.coinsNoneFrozen,
              accent: data.hasFrozen ? colors.info : null,
            ),
          ),
        ],
      ),
    );
  }
}

import 'package:bull_ui/bull_ui.dart';

typedef CoinsSummaryData = ({
  String totalLabel,
  String total,
  Widget? fiat,
  String frozenLabel,
  String frozen,
  String frozenSubtitle,
  bool hasFrozen,
});

/// The two-stat summary bar at the top of the Coins list (§14):
/// left = total coins count + total amount; right = frozen amount + spendable.
/// The frozen stat turns info-blue when any coin is frozen.
class CoinsSummaryBar extends StatelessWidget {
  const CoinsSummaryBar({super.key, required this.data});

  final CoinsSummaryData data;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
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
                BullStatTile(label: data.totalLabel, value: data.total),
                ?data.fiat,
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
              label: data.frozenLabel,
              value: data.frozen,
              sub: data.frozenSubtitle,
              accent: data.hasFrozen ? colors.info : null,
            ),
          ),
        ],
      ),
    );
  }
}

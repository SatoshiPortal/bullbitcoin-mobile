import 'package:bull_ui/bull_ui.dart'
    show
        BuildContext,
        BullAmount,
        BullThemeX,
        BullTypographyX,
        PlaceholderAlignment,
        StatelessWidget,
        Text,
        TextBaseline,
        TextSpan,
        Widget,
        WidgetSpan;
import 'package:primitives/primitives.dart' show Sats;

/// `{n} UTXOs · {frozen} frozen`, the frozen clause omitted when nothing is
/// frozen. The frozen amount follows the default BTC/sats unit. It is
/// display-only because the entry is already tappable.
class CoinsEntrySubtitleText extends StatelessWidget {
  const CoinsEntrySubtitleText({
    super.key,
    required this.count,
    required this.frozenSat,
    required this.frozenPrefix,
    required this.frozenSuffix,
  });

  final String count;
  final BigInt frozenSat;
  final String frozenPrefix;
  final String frozenSuffix;

  @override
  Widget build(BuildContext context) {
    final style = context.bullType.caption.copyWith(
      color: context.bull.textMuted,
    );
    if (frozenSat <= BigInt.zero) return Text(count, style: style);

    return Text.rich(
      TextSpan(
        style: style,
        children: [
          TextSpan(text: '$count · $frozenPrefix'),
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: BullAmount(
              magnitude: Sats(frozenSat),
              interactive: false,
              style: style,
              color: style.color,
            ),
          ),
          if (frozenSuffix.isNotEmpty) TextSpan(text: frozenSuffix),
        ],
      ),
    );
  }
}

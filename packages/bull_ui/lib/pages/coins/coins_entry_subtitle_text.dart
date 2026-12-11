import 'package:bull_ui/bull_ui.dart'
    show
        BuildContext,
        BullThemeX,
        BullTypographyX,
        PlaceholderAlignment,
        StatelessWidget,
        Text,
        TextBaseline,
        TextSpan,
        TextStyle,
        Widget,
        WidgetSpan;

/// `{n} UTXOs · {frozen} frozen`, the frozen clause omitted when nothing is
/// frozen. The frozen amount follows the default BTC/sats unit. It is
/// display-only because the entry is already tappable.
class CoinsEntrySubtitleText extends StatelessWidget {
  const CoinsEntrySubtitleText({
    super.key,
    required this.count,
    required this.frozenAmount,
    required this.frozenPrefix,
    required this.frozenSuffix,
  });

  final String count;
  final Widget Function(TextStyle style)? frozenAmount;
  final String frozenPrefix;
  final String frozenSuffix;

  @override
  Widget build(BuildContext context) {
    final style = context.bullType.caption.copyWith(
      color: context.bull.textMuted,
    );
    final frozenAmount = this.frozenAmount;
    if (frozenAmount == null) return Text(count, style: style);

    return Text.rich(
      TextSpan(
        style: style,
        children: [
          TextSpan(text: '$count · $frozenPrefix'),
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: frozenAmount(style),
          ),
          if (frozenSuffix.isNotEmpty) TextSpan(text: frozenSuffix),
        ],
      ),
    );
  }
}

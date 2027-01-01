import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart' show FormatAmount;

import 'coins_page.dart';

/// Fiat caption of a coin row or the wallet-level coins summary.
class CoinsFiatLine extends StatelessWidget {
  const CoinsFiatLine({
    super.key,
    required this.sats,
    required this.rate,
    required this.summary,
    required this.hidden,
  });

  final BigInt sats;
  final CoinsFiatRate? rate;
  final bool summary;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final quote = rate;
    if (quote == null) return const SizedBox.shrink();
    final fiat = FormatAmount.listedFiatMagnitude(
      sats.toInt(),
      rate: quote.rate,
    );
    if (fiat == null) return const SizedBox.shrink();
    final caption = context.bullType.caption.copyWith(
      color: context.bull.textMuted,
    );
    final style = summary
        ? caption
        : caption.copyWith(
            fontWeight: FontWeight.w500,
            fontFeatures: const [FontFeature.tabularFigures()],
          );
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: hidden
          ? Text('••••', style: style)
          : BullAmountText(amount: fiat, unit: quote.currency, style: style),
    );
  }
}

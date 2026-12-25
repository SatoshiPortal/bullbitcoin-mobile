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
    final fiat = quote == null
        ? null
        : FormatAmount.listedFiat(
            sats.toInt(),
            quote.currency,
            rate: quote.rate,
          );
    if (fiat == null) return const SizedBox.shrink();
    final style = context.bullType.caption.copyWith(
      color: context.bull.textMuted,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(
        hidden ? '••••' : fiat,
        style: summary
            ? style
            : style.copyWith(
                fontWeight: FontWeight.w500,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
      ),
    );
  }
}

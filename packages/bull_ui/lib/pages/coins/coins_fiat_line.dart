import 'package:bull_ui/bull_ui.dart';

/// Fiat caption of a coin row or the wallet-level coins summary.
class CoinsFiatLine extends StatelessWidget {
  const CoinsFiatLine({
    super.key,
    required this.fiat,
    required this.summary,
    required this.hidden,
  });

  final String? fiat;
  final bool summary;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final fiat = this.fiat;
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

import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Wallet variants, each drawn as a [BullWalletBadge] in its own colour.
enum BullWalletBadgeKind {
  /// Standard Bitcoin on-chain wallet.
  bitcoin,

  /// Instant / Liquid / Lightning wallet.
  liquid,

  /// Hardware signer or watch-only wallet.
  device,

  /// Silent Payments wallet.
  silent,

  /// Ark experimental wallet.
  ark,
}

/// The wallet's colour marker: a small rounded square, the same one the
/// wallet cards on the home screen show. Never a logo.
class BullWalletBadge extends StatelessWidget {
  const BullWalletBadge({
    super.key,
    required this.kind,
    this.size = BullWalletMarker.defaultSize,
  });

  final BullWalletBadgeKind kind;
  final double size;

  static Color colorOf(BuildContext context, BullWalletBadgeKind kind) {
    final colors = context.bull;
    return switch (kind) {
      BullWalletBadgeKind.bitcoin ||
      BullWalletBadgeKind.silent => colors.bitcoinOrange,
      BullWalletBadgeKind.liquid => colors.liquidTeal,
      BullWalletBadgeKind.ark => colors.arkBlue,
      BullWalletBadgeKind.device => colors.textMuted,
    };
  }

  @override
  Widget build(BuildContext context) =>
      BullWalletMarker(color: colorOf(context, kind), size: size);
}

/// A rounded colour square marking a wallet or a rail by its colour alone.
class BullWalletMarker extends StatelessWidget {
  const BullWalletMarker({
    super.key,
    required this.color,
    this.size = defaultSize,
  });

  static const double defaultSize = 14;

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(context.bullShapes.badge),
      ),
    ),
  );
}

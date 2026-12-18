import 'package:bull_ui/src/theme/bull_icon.dart';
import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

/// Visual account/network emblem variants rendered by [BullWalletBadge].
enum BullWalletBadgeKind {
  /// Standard Bitcoin on-chain wallet (crisp circular Bitcoin SVG emblem).
  bitcoin,

  /// Instant / Liquid / Lightning wallet (crisp circular Liquid SVG emblem).
  liquid,

  /// Hardware signer or watch-only wallet (device icon badge).
  device,

  /// Silent Payments wallet (shield icon badge).
  silent,

  /// Ark experimental wallet (Ark badge).
  ark,
}

/// Shared wallet/network badge primitive owning the vector Bitcoin & Liquid
/// emblems and matching container badges so every wallet surface renders
/// identical proportions and sharpness.
class BullWalletBadge extends StatelessWidget {
  const BullWalletBadge({super.key, required this.kind, this.size = 28});

  static const String _bitcoinAsset = 'assets/logos/bitcoin.svg';
  static const String _liquidAsset = 'assets/logos/liquid.svg';

  final BullWalletBadgeKind kind;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final iconSize = size * 0.6;
    return switch (kind) {
      BullWalletBadgeKind.bitcoin => SvgPicture.asset(
        _bitcoinAsset,
        package: 'bull_ui',
        width: size,
        height: size,
        excludeFromSemantics: true,
      ),
      BullWalletBadgeKind.liquid => SvgPicture.asset(
        _liquidAsset,
        package: 'bull_ui',
        width: size,
        height: size,
        excludeFromSemantics: true,
      ),
      BullWalletBadgeKind.device => _box(
        context,
        background: colors.surface,
        icon: BullIcon(BullIcons.device, size: iconSize, color: colors.text),
      ),
      BullWalletBadgeKind.silent => _box(
        context,
        background: colors.surface,
        icon: BullIcon(BullIcons.privacy, size: iconSize, color: colors.text),
      ),
      BullWalletBadgeKind.ark => _box(
        context,
        background: colors.arkBlue,
        icon: BullIcon(
          BullIcons.boltOutlined,
          size: iconSize,
          color: colors.onPrimary,
        ),
      ),
    };
  }

  Widget _box(
    BuildContext context, {
    required Color background,
    required Widget icon,
  }) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(context.bullShapes.key),
    ),
    alignment: Alignment.center,
    child: ExcludeSemantics(child: icon),
  );
}

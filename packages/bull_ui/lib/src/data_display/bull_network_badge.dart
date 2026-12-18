import 'package:bull_ui/src/theme/app_colors.dart';
import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:material_ui/material_ui.dart';

/// High-contrast pill badge marking a non-mainnet network (e.g. Regtest,
/// Testnet, Signet) over dark hero chrome.
class BullNetworkBadge extends StatelessWidget {
  const BullNetworkBadge({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.light.warning,
        borderRadius: BorderRadius.circular(context.bullShapes.badge),
      ),
      child: Text(
        label.toUpperCase(),
        style: context.bullType.caption.copyWith(
          color: colors.onPrimary,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.1,
          height: 1.1,
        ),
      ),
    );
  }
}

import 'package:bull_ui/src/layout/gap.dart';
import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:material_ui/material_ui.dart';

/// Small translucent badge shown in the Home header above the balance.
class BullHeaderBadge extends StatelessWidget {
  const BullHeaderBadge({super.key, required this.icon, required this.label});

  final Widget icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return Container(
      constraints: const BoxConstraints(minHeight: 24),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: colors.scrim.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(context.bullShapes.badge),
        border: Border.all(color: colors.onPrimary.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconTheme.merge(
            data: IconThemeData(color: colors.onPrimary, size: 14),
            child: icon,
          ),
          const Gap(7),
          Flexible(
            child: Text(
              label.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.bullType.caption.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: 1.3,
                color: colors.onPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

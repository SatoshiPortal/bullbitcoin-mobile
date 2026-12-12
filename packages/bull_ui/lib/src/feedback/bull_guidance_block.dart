import 'package:bull_ui/src/data_display/bull_icon_box.dart';
import 'package:bull_ui/src/layout/gap.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:material_ui/material_ui.dart';

/// An explanatory heading and message led by a decorative boxed icon.
final class BullGuidanceBlock extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;

  /// Spacing above the message, normally [BullSpacing.xxs].
  final double messageGap;

  const BullGuidanceBlock({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.messageGap = BullSpacing.xxs,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: BullIconBox(
            size: BullSizes.guidanceIconBox,
            child: Icon(icon, size: BullSizes.guidanceIcon),
          ),
        ),
        const Gap(BullSpacing.md),
        Semantics(
          header: true,
          child: Text(
            title,
            style: context.bullType.sheetTitle.copyWith(color: colors.text),
          ),
        ),
        Gap(messageGap),
        Text(
          message,
          style: context.bullType.body.copyWith(color: colors.textSecondary),
        ),
      ],
    );
  }
}

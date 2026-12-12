import 'package:material_ui/material_ui.dart';

import '../layout/gap.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';
import '../theme/bull_typography.dart';

/// Semantic accent applied to the status icon, never to its text.
enum BullStatusTone { neutral, warning, success, error }

/// A heading and optional details, progress, and action for a single status.
final class BullStatusBlock extends StatelessWidget {
  final IconData icon;
  final BullStatusTone tone;
  final String title;
  final String? description;
  final Widget? progress;
  final Widget? action;

  const BullStatusBlock({
    super.key,
    required this.icon,
    required this.tone,
    required this.title,
    this.description,
    this.progress,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final iconColor = switch (tone) {
      BullStatusTone.neutral => colors.textMuted,
      BullStatusTone.warning => colors.warning,
      BullStatusTone.success => colors.success,
      BullStatusTone.error => colors.error,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Row(
            children: [
              ExcludeSemantics(
                child: Icon(
                  icon,
                  color: iconColor,
                  size: BullSizes.guidanceIcon,
                ),
              ),
              const Gap(BullSpacing.xs),
              Expanded(
                child: Text(
                  title,
                  style: context.bullType.subtitle.copyWith(color: colors.text),
                ),
              ),
            ],
          ),
        ),
        if (description case final detail?) ...[
          const Gap(BullSpacing.xxs),
          Text(
            detail,
            style: context.bullType.body.copyWith(color: colors.textMuted),
          ),
        ],
        if (progress case final indicator?) ...[
          const Gap(BullSpacing.sm),
          indicator,
        ],
        if (action case final button?) ...[
          const Gap(BullSpacing.md),
          Align(alignment: AlignmentDirectional.centerStart, child: button),
        ],
      ],
    );
  }
}

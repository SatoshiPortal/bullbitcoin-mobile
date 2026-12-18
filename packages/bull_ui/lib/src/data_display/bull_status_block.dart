import 'package:material_ui/material_ui.dart';

import '../layout/gap.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';
import '../theme/bull_typography.dart';

/// Semantic status accent. The status block applies it to its icon only.
enum BullStatusTone { neutral, warning, success, error }

extension BullStatusToneText on BullStatusTone {
  /// The corresponding theme foreground for a short status label.
  Color textColor(BuildContext context) => switch (this) {
    BullStatusTone.neutral => context.bull.textMuted,
    BullStatusTone.warning => context.bull.warning,
    BullStatusTone.success => context.bull.success,
    BullStatusTone.error => context.bull.error,
  };
}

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
    final iconColor = tone.textColor(context);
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

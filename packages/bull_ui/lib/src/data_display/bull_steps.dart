import 'package:material_ui/material_ui.dart';

import '../layout/gap.dart';
import '../theme/bull_icon.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';
import '../theme/bull_typography.dart';

/// Where a step of [BullSteps] stands.
enum BullStepState { done, current, upcoming }

/// One step of [BullSteps].
final class BullStep {
  final String label;
  final String? caption;
  final BullStepState state;

  const BullStep(
    this.label, {
    this.caption,
    this.state = BullStepState.upcoming,
  });
}

/// A short vertical list of steps (prototype `.steps`): a mark per step,
/// checked once done and filled while current, joined by a line.
class BullSteps extends StatelessWidget {
  const BullSteps({super.key, required this.steps});

  final List<BullStep> steps;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final type = context.bullType;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, step) in steps.indexed)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: BullSpacing.lg,
                  child: Column(
                    children: [
                      _Mark(state: step.state),
                      if (index < steps.length - 1)
                        Expanded(
                          child: VerticalDivider(
                            width: 1,
                            thickness: 1,
                            color: colors.outlineVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                const Gap(BullSpacing.sm),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: BullSpacing.md),
                    child: Semantics(
                      selected: step.state == BullStepState.current,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            step.label,
                            style: type.body.copyWith(
                              fontWeight: FontWeight.w600,
                              color: step.state == BullStepState.upcoming
                                  ? colors.textMuted
                                  : colors.text,
                            ),
                          ),
                          if (step.caption case final caption?)
                            Text(
                              caption,
                              style: type.caption.copyWith(
                                color: colors.textMuted,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Mark extends StatelessWidget {
  const _Mark({required this.state});

  final BullStepState state;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return ExcludeSemantics(
      child: Container(
        width: 20,
        height: 20,
        margin: const EdgeInsets.only(top: 1),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: switch (state) {
            BullStepState.done => colors.text,
            BullStepState.current => colors.primary,
            BullStepState.upcoming => colors.transparent,
          },
          border: Border.all(
            color: switch (state) {
              BullStepState.done => colors.text,
              BullStepState.current => colors.primary,
              BullStepState.upcoming => colors.outline,
            },
            width: 1.5,
          ),
        ),
        child: state == BullStepState.done
            ? Icon(BullIcons.check, size: 14, color: colors.background)
            : null,
      ),
    );
  }
}

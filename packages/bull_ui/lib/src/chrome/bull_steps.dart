import 'package:material_ui/material_ui.dart';

import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';
import '../theme/bull_typography.dart';

/// One entry of a [BullSteps] rail.
class BullStep {
  /// Creates a step with a [label] and an optional [caption].
  const BullStep(this.label, {this.caption});

  /// The step title, supplied by the caller.
  final String label;

  /// An optional muted line under the title.
  final String? caption;
}

/// A vertical progress rail through labelled steps.
///
/// Completed steps show a filled ink marker, the current step a primary ring
/// and dot, and upcoming steps a hairline ring. [currentIndex] is zero-based.
class BullSteps extends StatelessWidget {
  /// Creates a vertical rail from [steps].
  ///
  /// The constructor is const, so the upper bound of [currentIndex] is
  /// asserted at build time in debug.
  const BullSteps({
    super.key,
    required this.steps,
    required this.currentIndex,
    this.semanticLabel,
  }) : assert(currentIndex >= 0);

  /// The ordered steps, top to bottom.
  final List<BullStep> steps;

  /// The zero-based index of the current step.
  final int currentIndex;

  /// An optional label for the rail as a whole.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    assert(steps.isNotEmpty);
    assert(
      currentIndex < steps.length,
      'currentIndex $currentIndex is past the last step',
    );
    final rail = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var index = 0; index < steps.length; index++)
          _StepRow(
            step: steps[index],
            index: index,
            isLast: index == steps.length - 1,
            isDone: index < currentIndex,
            isCurrent: index == currentIndex,
          ),
      ],
    );
    final semanticLabel = this.semanticLabel;
    if (semanticLabel == null) return rail;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: semanticLabel,
      child: rail,
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.step,
    required this.index,
    required this.isLast,
    required this.isDone,
    required this.isCurrent,
  });

  final BullStep step;
  final int index;
  final bool isLast;
  final bool isDone;
  final bool isCurrent;

  static const double _marker = 16;
  static const double _gutter = 30;
  static const double _connector = 2;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final type = context.bullType;
    final caption = step.caption;
    final upcoming = !isDone && !isCurrent;
    final connectorColor = isDone ? colors.text : colors.outlineVariant;
    final aboveColor = index == 0
        ? colors.transparent
        : isDone || isCurrent
        ? colors.text
        : colors.outlineVariant;
    return Semantics(
      label: caption == null ? step.label : '${step.label} $caption',
      selected: isCurrent,
      child: ExcludeSemantics(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: _gutter,
                  child: Stack(
                    alignment: Alignment.topCenter,
                    children: [
                      Positioned(
                        top: 0,
                        height: _marker / 2,
                        child: SizedBox(
                          width: _connector,
                          child: ColoredBox(color: aboveColor),
                        ),
                      ),
                      Positioned(
                        top: _marker / 2,
                        bottom: 0,
                        child: SizedBox(
                          width: _connector,
                          child: ColoredBox(
                            color: isLast ? colors.transparent : connectorColor,
                          ),
                        ),
                      ),
                      Container(
                        width: _marker,
                        height: _marker,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isDone ? colors.text : colors.transparent,
                          border: isDone
                              ? null
                              : isCurrent
                              ? Border.all(color: colors.primary, width: 2)
                              : Border.all(color: colors.outlineVariant),
                        ),
                        child: isCurrent
                            ? Center(
                                child: Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: colors.primary,
                                  ),
                                ),
                              )
                            : null,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      left: BullSpacing.sm,
                      bottom: isLast ? 0 : BullSpacing.md,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          step.label,
                          style: type.body.copyWith(
                            fontWeight: FontWeight.w600,
                            color: upcoming ? colors.textMuted : colors.text,
                          ),
                        ),
                        if (caption != null)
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
              ],
            ),
          ),
        ),
      ),
    );
  }
}

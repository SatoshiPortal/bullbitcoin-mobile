import 'package:bull_ui/src/layout/gap.dart';
import 'package:bull_ui/src/overlays/bull_bottom_sheet.dart';
import 'package:bull_ui/src/theme/bull_glyph.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:material_ui/material_ui.dart';

/// A bottom sheet that lists numbered instruction steps.
///
/// Shows a sheet [title], an optional muted [subtitle] and a scrollable list
/// of auto-numbered [instructions]. Use [BullInstructionsSheet.show] to present it
/// through [BullBottomSheet].
class BullInstructionsSheet extends StatelessWidget {
  const BullInstructionsSheet({
    super.key,
    required this.title,
    this.subtitle,
    required this.instructions,
    this.onClose,
    this.closeTooltip,
  });

  /// Sheet header title.
  final String title;

  /// Optional descriptive subtitle under the title.
  final String? subtitle;

  /// The instruction lines, rendered as a numbered list.
  final List<String> instructions;

  /// Invoked by the close icon; defaults to popping the sheet.
  final VoidCallback? onClose;

  /// Name of the close control; the Material close label when omitted.
  final String? closeTooltip;

  /// Present the instructions sheet via [BullBottomSheet].
  static Future<void> show(
    BuildContext context, {
    required String title,
    String? subtitle,
    required List<String> instructions,
    VoidCallback? onClose,
    String? closeTooltip,
  }) {
    return BullBottomSheet.show(
      context: context,
      child: BullInstructionsSheet(
        title: title,
        subtitle: subtitle,
        instructions: instructions,
        onClose: onClose,
        closeTooltip: closeTooltip,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final type = context.bullType;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.8,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: BullSpacing.page,
              end: BullSpacing.xs,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    namesRoute: true,
                    child: Text(title, style: type.sheetTitle),
                  ),
                ),
                IconButton(
                  tooltip:
                      closeTooltip ??
                      MaterialLocalizations.of(context).closeButtonTooltip,
                  onPressed: onClose ?? () => Navigator.of(context).pop(),
                  icon: const BullGlyph(BullGlyphShape.close),
                  style: IconButton.styleFrom(
                    minimumSize: const Size.square(BullSizes.touchTarget),
                  ),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: BullSpacing.page),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (subtitle case final text?) ...[
                    Text(
                      text,
                      style: type.body.copyWith(color: colors.textMuted),
                    ),
                    const Gap(BullSpacing.sm),
                  ],
                  for (final (index, text) in instructions.indexed)
                    _InstructionStep(number: index + 1, text: text),
                ],
              ),
            ),
          ),
          const Gap(BullSpacing.lg),
        ],
      ),
    );
  }
}

/// One numbered step (prototype `i-hw-help`): an ink disc carrying the
/// number, then the instruction in medium weight over a hairline.
class _InstructionStep extends StatelessWidget {
  const _InstructionStep({required this.number, required this.text});

  final int number;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final type = context.bullType;
    return Semantics(
      container: true,
      label: '$number. $text',
      child: ExcludeSemantics(
        child: Container(
          constraints: const BoxConstraints(minHeight: BullSizes.rowCompact),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: colors.outlineVariant)),
          ),
          padding: const EdgeInsets.symmetric(vertical: BullSpacing.sm),
          child: Row(
            children: [
              Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.text,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  '$number',
                  style: type.caption.copyWith(
                    color: colors.background,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Gap(BullSpacing.sm),
              Expanded(
                child: Text(
                  text,
                  style: type.body.copyWith(
                    color: colors.text,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

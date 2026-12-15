import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:material_ui/material_ui.dart';

import '../buttons/bull_inline_buttons.dart';
import '../layout/gap.dart';
import '../theme/bull_icon.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';
import '../theme/bull_typography.dart';
import 'copy_with_feedback.dart';

/// A single immutable note. Long-press the text to copy it, or delete it.
final class BullNoteRow extends StatelessWidget {
  final String note;
  final String deleteLabel;
  final VoidCallback onDelete;
  final String copiedMessage;
  final String? copyLabel;
  final String? label;

  const BullNoteRow({
    super.key,
    required this.note,
    required this.deleteLabel,
    required this.onDelete,
    required this.copiedMessage,
    this.copyLabel,
    this.label,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    void copy() => copyWithFeedback(context, note, copiedMessage);
    return Row(
      children: [
        if (label case final text?) ...[
          Expanded(
            flex: 2,
            child: Text(
              text,
              style: context.bullType.body.copyWith(color: colors.textMuted),
            ),
          ),
          const Gap(BullSpacing.md),
        ],
        Expanded(
          flex: 3,
          child: Semantics(
            label: note,
            onLongPress: copy,
            customSemanticsActions: {
              if (copyLabel case final text?)
                CustomSemanticsAction(label: text): copy,
            },
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onLongPress: copy,
                excludeFromSemantics: true,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: BullSizes.touchTarget,
                  ),
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    heightFactor: 1,
                    child: ExcludeSemantics(
                      child: Text(
                        note,
                        textAlign: TextAlign.end,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.bullType.body.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        BullInlineIconButton(
          tooltip: deleteLabel,
          onPressed: onDelete,
          icon: BullIcon(BullIcons.close, color: colors.textMuted),
        ),
      ],
    );
  }
}

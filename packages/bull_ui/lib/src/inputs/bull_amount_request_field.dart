import 'package:bull_ui/src/data_display/bull_amount.dart';
import 'package:bull_ui/src/data_display/bull_dashed_outline.dart';
import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:material_ui/material_ui.dart';

/// An optional amount to request (prototype `.reqamt`): a dashed row that
/// invites one ("Add an amount · Optional"), then a solid one that shows it
/// with Edit. Tapping either opens the caller's amount entry.
class BullAmountRequestField extends StatelessWidget {
  const BullAmountRequestField({
    super.key,
    required this.sats,
    required this.addLabel,
    required this.optionalLabel,
    required this.editLabel,
    required this.onTap,
  });

  /// The requested amount; null or zero while none is set.
  final int? sats;
  final String addLabel;
  final String optionalLabel;
  final String editLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final sats = this.sats;
    final set = sats != null && sats > 0;
    final radius = context.bullShapes.input;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            Expanded(
              child: set
                  ? BullAmount.signedSats(
                      sats,
                      interactive: false,
                      style: context.bullType.subtitle.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    )
                  : Text(
                      addLabel,
                      style: context.bullType.body.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
            ),
            if (set)
              ExcludeSemantics(
                child: Text(
                  editLabel.toUpperCase(),
                  style: context.bullType.sectionLabel.copyWith(
                    color: colors.primaryText,
                    decoration: TextDecoration.underline,
                    decorationColor: colors.primaryText,
                  ),
                ),
              )
            else
              ExcludeSemantics(
                child: Text(
                  optionalLabel,
                  style: context.bullType.caption.copyWith(
                    color: colors.textMuted,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    // One node: "Edit" with the amount, or "Add an amount, Optional".
    return Semantics(
      container: true,
      button: true,
      // Empty, the visible "Add an amount" names it.
      label: set ? editLabel : null,
      hint: set ? null : optionalLabel,
      child: Material(
        color: set ? colors.cardBackground : colors.transparent,
        shape: set
            ? RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(radius),
                side: BorderSide(color: colors.outline, width: 1.5),
              )
            : RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(radius),
              ),
        child: InkWell(
          borderRadius: BorderRadius.circular(radius),
          onTap: onTap,
          child: set ? row : BullDashedOutline(child: row),
        ),
      ),
    );
  }
}

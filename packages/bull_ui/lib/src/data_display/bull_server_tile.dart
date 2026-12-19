import 'package:bull_ui/src/theme/bull_icon.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:material_ui/material_ui.dart';

/// A server row shared by the Electrum and Mempool settings (prototype
/// `.li` in `st-electrum` and `st-mempool`): a status dot or a drag handle,
/// the server address in the identifier face, a caption that joins where the
/// server comes from, its status and its connection security, and an optional
/// delete button.
///
/// The row draws no outline of its own: stack rows in a `BullListGroup`.
/// Purely presentational: the caller supplies every label and colour.
class BullServerTile extends StatelessWidget {
  const BullServerTile({
    super.key,
    required this.title,
    required this.statusColor,
    required this.statusLabel,
    required this.badgeLabel,
    this.originLabel,
    this.badgeIsWarning = false,
    this.showDragHandle = false,
    this.disabled = false,
    this.disabledLabel,
    this.onDelete,
    this.deleteTooltip,
  }) : assert(
         onDelete == null || deleteTooltip != null,
         'A delete button needs a translated tooltip',
       );

  /// Server address.
  final String title;

  /// Colour of the status dot.
  final Color statusColor;

  /// Status text, for example "Online".
  final String statusLabel;

  /// Connection security text, for example "Encrypted". Ends the caption.
  final String badgeLabel;

  /// Where the server comes from, for example "Default". Leads the caption.
  final String? originLabel;

  /// Marks [badgeLabel] as a warning instead of a neutral fact.
  final bool badgeIsWarning;

  /// Replaces the status dot with a drag handle; [statusLabel] then takes
  /// [statusColor].
  final bool showDragHandle;

  /// Dims the row and greys the dot: the server is configured but not used.
  final bool disabled;

  /// Replaces [statusLabel] while [disabled], for example "Not used".
  final String? disabledLabel;

  /// Delete callback; the delete button is hidden when null.
  final VoidCallback? onDelete;

  /// Tooltip and accessible name of the delete button.
  final String? deleteTooltip;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final caption = context.bullType.caption.copyWith(color: colors.textMuted);
    final unused = disabled ? disabledLabel : null;
    final parts = <(String, Color?)>[
      if (originLabel case final origin?) (origin, null),
      // Without the dot, the status word carries the status colour.
      (unused ?? statusLabel, showDragHandle && !disabled ? statusColor : null),
      (badgeLabel, badgeIsWarning ? colors.warning : null),
    ];

    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _breakAtSeparators(title),
          semanticsLabel: title,
          style: context.bullType.identifier.copyWith(
            fontSize: context.bullType.label.fontSize,
            color: colors.text,
          ),
        ),
        const SizedBox(height: 2),
        Wrap(
          children: [
            for (final (index, (label, color)) in parts.indexed) ...[
              if (index > 0)
                ExcludeSemantics(child: Text(' · ', style: caption)),
              Text(label, style: caption.copyWith(color: color)),
            ],
          ],
        ),
      ],
    );

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: BullSizes.row),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: BullSpacing.xs),
        child: Row(
          children: [
            if (showDragHandle)
              ExcludeSemantics(
                child: BullIcon(
                  BullIcons.dragHandle,
                  size: 20,
                  color: colors.textMuted,
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: disabled ? colors.outline : statusColor,
                  ),
                ),
              ),
            const SizedBox(width: BullSpacing.sm),
            Expanded(
              child: disabled ? Opacity(opacity: 0.6, child: text) : text,
            ),
            if (onDelete != null)
              IconButton(
                icon: BullIcon(BullIcons.deleteOutline, color: colors.text),
                tooltip: deleteTooltip,
                constraints: const BoxConstraints(
                  minWidth: BullSizes.touchTarget,
                  minHeight: BullSizes.touchTarget,
                ),
                onPressed: onDelete,
              ),
          ],
        ),
      ),
    );
  }

  /// Lets a long host name wrap after `.`, `:` or `-` instead of inside a
  /// word, by inserting zero-width spaces; the semantics keep the raw title.
  static String _breakAtSeparators(String value) =>
      value.replaceAllMapped(RegExp('[.:-]'), (m) => '${m[0]}\u200B');
}

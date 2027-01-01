import 'package:bull_ui/src/theme/bull_icon.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:material_ui/material_ui.dart';

/// A label and its value on one line (prototype `.kv`), for payment summaries
/// such as To, Fee and Total.
///
/// Rows of a group are separated by hairlines; the [total] row closes the
/// group with an ink rule above it and a stronger label. A row with [onTap]
/// shows a chevron after its value.
class BullSummaryRow extends StatelessWidget {
  const BullSummaryRow({
    super.key,
    required this.label,
    required this.value,
    this.total = false,
    this.divider = true,
    this.onTap,
    this.reserveChevron = false,
  });

  /// Convenience for a plain text value.
  BullSummaryRow.text({
    super.key,
    required this.label,
    required String value,
    this.total = false,
    this.divider = true,
    this.onTap,
    this.reserveChevron = false,
    TextStyle? style,
  }) : value = Text(value, textAlign: TextAlign.end, style: style);

  final String label;
  final Widget value;
  final bool total;

  /// Draws the hairline under a non-total row.
  final bool divider;
  final VoidCallback? onTap;

  /// Aligns this row with adjacent rows that show a chevron.
  final bool reserveChevron;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final type = context.bullType;
    // A total reads at body size, a plain row at label size.
    final labelStyle = total
        ? type.body.copyWith(fontWeight: FontWeight.w700, color: colors.text)
        : type.label.copyWith(
            fontWeight: FontWeight.w400,
            color: colors.textMuted,
          );
    final valueStyle = (total ? type.body : type.label).copyWith(
      fontWeight: FontWeight.w700,
      color: colors.text,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final row = Container(
      // A tappable row keeps a 48 dp target.
      constraints: BoxConstraints(minHeight: onTap == null ? 44 : 48),
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: Border(
          top: total
              ? BorderSide(color: colors.text, width: 1.5)
              : BorderSide.none,
          bottom: !total && divider
              ? BorderSide(color: colors.outlineVariant)
              : BorderSide.none,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(label, style: labelStyle),
          const SizedBox(width: 16),
          Expanded(
            child: DefaultTextStyle.merge(
              style: valueStyle,
              textAlign: TextAlign.end,
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: value,
              ),
            ),
          ),
          if (onTap != null || reserveChevron) ...[
            const SizedBox(width: 4),
            if (onTap != null)
              BullIcon(
                BullIcons.chevronRight,
                size: 16,
                color: colors.textMuted,
              )
            else
              const SizedBox(width: 16),
          ],
        ],
      ),
    );
    if (onTap == null) return row;
    return Semantics(
      button: true,
      child: InkWell(onTap: onTap, child: row),
    );
  }
}

/// A centred, uppercase "More options" / "Fewer options" disclosure (prototype
/// `.more`) that opens or folds the less used options of a screen.
class BullMoreOptionsLink extends StatelessWidget {
  const BullMoreOptionsLink({
    super.key,
    required this.label,
    required this.onPressed,
    this.expanded = false,
    this.summary,
  });

  static const double _chevronGap = 8;
  static const double _chevronSize = 18;

  final String label;
  final VoidCallback? onPressed;

  /// Points the chevron up when the options are shown.
  final bool expanded;

  /// What is set among the options, shown under the label (for example the
  /// receiving wallet and payjoin).
  final String? summary;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final summary = this.summary;
    // Named by its own wording, not the capitals it is drawn in.
    return Semantics(
      button: true,
      expanded: expanded,
      label: label,
      value: summary,
      excludeSemantics: true,
      onTap: onPressed,
      child: InkWell(
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // Balances the chevron, so the label itself is centred
                    // and lines up with other centred links under it.
                    const SizedBox(width: _chevronGap + _chevronSize),
                    Flexible(
                      child: Text(
                        label.toUpperCase(),
                        textAlign: TextAlign.center,
                        style: context.bullType.sectionLabel.copyWith(
                          letterSpacing: 1,
                          color: colors.text,
                        ),
                      ),
                    ),
                    const SizedBox(width: _chevronGap),
                    AnimatedRotation(
                      turns: expanded ? 0.5 : 0,
                      duration: const Duration(milliseconds: 150),
                      child: BullIcon(
                        BullIcons.expandMore,
                        size: _chevronSize,
                        color: colors.text,
                      ),
                    ),
                  ],
                ),
                if (summary != null && summary.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      summary,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.bullType.caption.copyWith(
                        color: colors.textMuted,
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

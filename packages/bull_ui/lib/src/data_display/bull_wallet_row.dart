import 'package:material_ui/material_ui.dart';

import '../layout/gap.dart';
import '../theme/bull_icon.dart';
import '../theme/bull_shapes.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_typography.dart';

/// One flat account row of the Field Manual lists.
///
/// A leading tile, a title with one optional line below it, and a trailing
/// value or widget make one account. That line is either a muted [subtitle] or
/// a caller widget in [detail], such as a progress bar. The list owns the
/// horizontal gutters, so the row only pads itself vertically and draws a
/// bottom hairline in the theme border colour; pass `showDivider: false` on
/// the last row of a list.
///
/// When [onTap] is set the whole row is one tap target and a single button in
/// semantics, labelled with the title, the value and the subtitle. Without
/// [onTap] the row keeps the same layout and is not a button.
class BullWalletRow extends StatelessWidget {
  /// Creates an account row.
  const BullWalletRow({
    super.key,
    required this.title,
    this.subtitle,
    this.detail,
    this.iconData,
    this.iconColor,
    this.tagColor,
    this.value,
    this.trailing,
    this.showChevron = false,
    this.showDivider = true,
    this.onTap,
    this.semanticLabel,
  }) : assert(
         subtitle == null || detail == null,
         'Pass either subtitle or detail, not both.',
       );

  /// The row's minimum height, in logical px.
  static const double height = 68;

  /// The leading tile's side, in logical px.
  static const double _tileSize = 40;

  /// The leading icon and chevron size, in logical px.
  static const double _iconSize = 22;

  /// The width of the accent bar, in logical px.
  static const double _tagWidth = 3;

  /// The gap between the leading, title and trailing slots, in logical px.
  static const double _gap = 14;

  /// The row's primary label.
  final String title;

  /// An optional muted line one pixel below [title]; [detail] replaces it.
  final String? subtitle;

  /// An optional widget eight pixels below [title], such as a progress bar.
  ///
  /// Pass either [subtitle] or [detail], not both: they share the same line.
  /// The widget is excluded from the row's semantics, so pass [semanticLabel]
  /// when the detail (a progress ratio, say) must be announced.
  final Widget? detail;

  /// An optional glyph centred in the leading tile.
  final IconData? iconData;

  /// The leading glyph's colour; the theme's text colour when null.
  final Color? iconColor;

  /// An optional accent bar flush left, drawn at full row height.
  final Color? tagColor;

  /// An optional value rendered right-aligned in tabular figures.
  final String? value;

  /// An optional trailing widget; it wins over [value] when both are given.
  final Widget? trailing;

  /// Whether to draw a muted chevron after the trailing slot.
  final bool showChevron;

  /// Whether to draw the bottom hairline; false on the last row of a list.
  final bool showDivider;

  /// Makes the whole row one tap target when set.
  final VoidCallback? onTap;

  /// An explicit semantic label; otherwise title, value and subtitle.
  final String? semanticLabel;

  String get _semanticLabel {
    final label = semanticLabel;
    if (label != null) return label;
    // A trailing widget hides the value; do not announce what is not shown.
    return [title, if (trailing == null) ?value, ?subtitle].join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final type = context.bullType;
    final radius = BorderRadius.circular(context.bullShapes.button);
    final tagColor = this.tagColor;
    final value = this.value;
    final trailing =
        this.trailing ??
        (value == null
            ? null
            : ExcludeSemantics(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: type.body.copyWith(
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: colors.text,
                  ),
                ),
              ));
    return Semantics(
      container: true,
      button: onTap != null,
      label: _semanticLabel,
      child: MergeSemantics(
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: radius,
            child: Container(
              constraints: const BoxConstraints(minHeight: height),
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(
                border: Border(
                  left: tagColor == null
                      ? BorderSide.none
                      : BorderSide(color: tagColor, width: _tagWidth),
                  bottom: showDivider
                      ? BorderSide(color: colors.border)
                      : BorderSide.none,
                ),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final maxTrailingWidth = constraints.hasBoundedWidth
                      ? constraints.maxWidth * 0.5
                      : null;
                  return Row(
                    children: [
                      if (iconData != null) ...[
                        ExcludeSemantics(
                          child: Container(
                            width: _tileSize,
                            height: _tileSize,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: colors.surfaceContainer,
                              borderRadius: BorderRadius.circular(
                                context.bullShapes.button,
                              ),
                            ),
                            child: Icon(
                              iconData,
                              size: _iconSize,
                              color: iconColor ?? colors.text,
                            ),
                          ),
                        ),
                        const Gap(_gap),
                      ],
                      Expanded(
                        child: ExcludeSemantics(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type.subtitle.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: colors.text,
                                ),
                              ),
                              if (subtitle != null) ...[
                                const Gap(1),
                                Text(
                                  subtitle!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: type.caption.copyWith(
                                    color: colors.textMuted,
                                  ),
                                ),
                              ] else if (detail != null) ...[
                                // `.mt8` in the prototype: a bar sits
                                // further from the title than a subtitle.
                                const Gap(8),
                                detail!,
                              ],
                            ],
                          ),
                        ),
                      ),
                      if (trailing != null) ...[
                        const Gap(_gap),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: maxTrailingWidth ?? double.infinity,
                          ),
                          child: trailing,
                        ),
                      ],
                      if (showChevron) ...[
                        const Gap(_gap),
                        ExcludeSemantics(
                          child: Icon(
                            BullIcons.chevronRight,
                            size: _iconSize,
                            color: colors.textMuted,
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

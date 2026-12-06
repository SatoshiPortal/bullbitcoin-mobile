import 'package:material_ui/material_ui.dart';

import '../theme/bull_theme.dart';
import '../theme/bull_typography.dart';

/// A small uppercase title above a list, with an optional trailing widget.
///
/// The component applies the caps itself, so callers pass the label as written
/// and a list never ships a sentence-case header. The label uses the caption
/// role at weight 700 with the eyebrow tracking, in the muted ink; the 24 px
/// above and 2 px below come from the prototype's `.sec` rule
/// (`margin: 24px 0 2px`), which sets the rhythm between a list and the
/// section that follows it.
///
/// The header draws no background, rule or horizontal gutter: the list owns
/// its gutters. A caller-supplied [trailing] widget keeps its own semantics,
/// its own sizing and the trailing edge; the label ellipsizes on one line
/// before the trailing widget.
class BullSectionHeader extends StatelessWidget {
  /// Creates a section header.
  const BullSectionHeader({
    super.key,
    required this.label,
    this.trailing,
    this.padding = const EdgeInsets.only(top: 24, bottom: 2),
  });

  /// The label, as written; the header uppercases it.
  final String label;

  /// An optional widget at the trailing edge of the line.
  final Widget? trailing;

  /// The vertical rhythm around the label.
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final trailing = this.trailing;
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(
            child: Text(
              label.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.bullType.caption.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: BullTypography.eyebrowLetterSpacing,
                color: context.bull.textMuted,
              ),
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing],
        ],
      ),
    );
  }
}

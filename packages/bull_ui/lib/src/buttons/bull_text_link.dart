import 'package:material_ui/material_ui.dart';

import '../data_display/bull_status_block.dart';
import '../data_display/offset_underline.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';
import '../theme/bull_typography.dart';

/// A value action whose underline is painted independently of the glyphs.
final class BullTextLink extends StatelessWidget {
  final String text;
  final VoidCallback onTap;
  final BullStatusTone? tone;
  final String? semanticsLabel;
  final TextAlign textAlign;

  const BullTextLink({
    super.key,
    required this.text,
    required this.onTap,
    this.tone,
    this.semanticsLabel,
    this.textAlign = TextAlign.start,
  });

  @override
  Widget build(BuildContext context) {
    final color = tone?.textColor(context) ?? context.bull.primaryText;
    final alignment = switch (textAlign) {
      TextAlign.right => Alignment.centerRight,
      TextAlign.left => Alignment.centerLeft,
      TextAlign.end => AlignmentDirectional.centerEnd,
      TextAlign.center => Alignment.center,
      _ => AlignmentDirectional.centerStart,
    };
    return Semantics(
      // Its own node: without a boundary the link merges into a surrounding
      // row or table, which then announces as a single button.
      container: true,
      label: semanticsLabel ?? text,
      button: true,
      enabled: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: BullSizes.touchTarget,
              minHeight: BullSizes.touchTarget,
            ),
            child: Align(
              widthFactor: 1,
              heightFactor: 1,
              alignment: alignment,
              child: ExcludeSemantics(
                child: OffsetUnderline(
                  text: text,
                  style: context.bullType.body.copyWith(color: color),
                  color: color,
                  textAlign: textAlign,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

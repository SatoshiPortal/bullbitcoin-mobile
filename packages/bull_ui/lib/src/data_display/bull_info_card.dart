import 'dart:math' as math;

import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:material_ui/material_ui.dart';
import 'package:bull_ui/src/layout/gap.dart';

/// A coloured info panel with a leading accent bar and info icon.
///
/// [tagColor] tints the accent bar, icon and title; [bgColor] is the fill.
/// Both are caller-supplied so the card can express any semantic colour. A
/// [tile] is drawn as the home's wallet cards instead: outlined, no accent
/// bar or icon, and only the title in [tagColor].
class BullInfoCard extends StatelessWidget {
  const BullInfoCard({
    super.key,
    this.title,
    required this.description,
    required this.tagColor,
    required this.bgColor,
    this.onTap,
    this.boldDescription = false,
    this.expanded,
    this.titleEndInset = 0,
    this.tile = false,
  });

  /// Lines of title and of description a collapsed card shows.
  static const int collapsedLines = 2;

  static const double _accentWidth = 4;
  static const double _padding = 8;
  static const double _tilePadding = 14;

  /// Whether [title] or [description] needs more than [collapsedLines] in a
  /// card of [width], so that expanding it would reveal more.
  static bool overflowsCollapsed(
    BuildContext context, {
    required String title,
    required String description,
    required double width,
    double titleEndInset = 0,
    bool tile = false,
  }) {
    final chrome = tile
        ? 2 * (_tilePadding + BullSizes.borderHairline)
        : _accentWidth +
              2 * _padding +
              _IconAndText._iconSize +
              _IconAndText._iconGap;
    final base = DefaultTextStyle.of(context).style
        .merge(context.bullType.body);
    bool overflows(String text, TextStyle style, double maxWidth) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        maxLines: collapsedLines,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: math.max(0, maxWidth));
      final exceeded = painter.didExceedMaxLines;
      painter.dispose();
      return exceeded;
    }

    final descriptionInset = title.isEmpty ? titleEndInset : 0;
    return overflows(
          description,
          base.merge(_descriptionStyle(context, tile)),
          width - chrome - descriptionInset,
        ) ||
        overflows(
          title,
          base.copyWith(fontWeight: _titleWeight(tile)),
          width - chrome - titleEndInset,
        );
  }

  static FontWeight _titleWeight(bool tile) =>
      tile ? FontWeight.w600 : FontWeight.w500;

  static TextStyle _descriptionStyle(BuildContext context, bool tile) {
    final type = context.bullType;
    return (tile ? type.label : type.body).copyWith(
      fontWeight: FontWeight.normal,
    );
  }

  /// Optional bold title shown above the description.
  final String? title;

  /// The body text.
  final String description;

  /// Accent colour for the bar, icon and title.
  final Color tagColor;

  /// Card background fill.
  final Color bgColor;

  /// Optional tap callback.
  final void Function()? onTap;

  /// Renders the description in bold when true.
  final bool boldDescription;

  /// Whether the texts are shown in full. When false each is cut to
  /// [collapsedLines]; null means the card does not expand.
  final bool? expanded;

  /// Space kept free after the title, or after the description when there is no
  /// title, for a control laid over the corner.
  final double titleEndInset;

  /// Draws the card as a tile of the home screen.
  final bool tile;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final title = this.title;
    final card = Container(
      constraints: onTap == null
          ? null
          : const BoxConstraints(minWidth: 48, minHeight: 48),
      clipBehavior: Clip.hardEdge,
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(context.bullShapes.card),
        border: tile ? Border.all(color: colors.cardBorder) : null,
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (!tile) Container(width: _accentWidth, color: tagColor),
            Expanded(
              child: Padding(
                padding: EdgeInsets.all(tile ? _tilePadding : _padding),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: _IconAndText(
                    iconColor: tile ? null : tagColor,
                    title: title != null && title.isNotEmpty ? title : null,
                    titleStyle: context.bullType.body.copyWith(
                      color: tagColor,
                      fontWeight: _titleWeight(tile),
                    ),
                    titleEndInset: titleEndInset,
                    description: description,
                    maxLines: expanded == false ? collapsedLines : null,
                    descriptionStyle: _descriptionStyle(context, tile).copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: boldDescription
                          ? FontWeight.bold
                          : FontWeight.normal,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return onTap == null
        ? card
        : Semantics(
            button: true,
            expanded: expanded,
            label: title != null && title.isNotEmpty
                ? '$title\n$description'
                : description,
            onTap: onTap,
            excludeSemantics: true,
            child: InkWell(onTap: onTap, child: card),
          );
  }
}

/// The icon sits on the first line of text, the title when there is one,
/// whatever the card's height or the text scale.
class _IconAndText extends StatelessWidget {
  const _IconAndText({
    required this.iconColor,
    required this.title,
    required this.titleStyle,
    required this.titleEndInset,
    required this.description,
    required this.maxLines,
    required this.descriptionStyle,
  });

  static const double _iconSize = 24;
  static const double _iconGap = 12;

  /// Null draws no icon and gives its space to the text.
  final Color? iconColor;
  final String? title;
  final TextStyle titleStyle;
  final double titleEndInset;
  final String description;
  final int? maxLines;
  final TextStyle descriptionStyle;

  @override
  Widget build(BuildContext context) {
    final title = this.title;
    final firstStyle = title == null ? descriptionStyle : titleStyle;
    final lineHeight = (TextPainter(
      text: TextSpan(text: 'A', style: firstStyle),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout()).height;
    final rowHeight = iconColor == null
        ? lineHeight
        : math.max(lineHeight, _iconSize);
    final overflow = maxLines == null ? null : TextOverflow.ellipsis;
    final textInset = (rowHeight - lineHeight) / 2;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (iconColor case final color?) ...[
          SizedBox(
            height: rowHeight,
            child: Center(
              child: Icon(
                Icons.info_outline_rounded,
                size: _iconSize,
                color: color,
              ),
            ),
          ),
          const Gap(_iconGap),
        ],
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(top: textInset),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (title != null) ...[
                  Padding(
                    padding: EdgeInsetsDirectional.only(end: titleEndInset),
                    child: Text(
                      title,
                      style: titleStyle,
                      maxLines: maxLines,
                      overflow: overflow,
                    ),
                  ),
                  const Gap(4),
                ],
                Padding(
                  padding: EdgeInsetsDirectional.only(
                    end: title == null ? titleEndInset : 0,
                  ),
                  child: Text(
                    description,
                    style: descriptionStyle,
                    maxLines: maxLines,
                    overflow: overflow,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

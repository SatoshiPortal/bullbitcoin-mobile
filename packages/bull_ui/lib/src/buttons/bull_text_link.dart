import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:material_ui/material_ui.dart';

import '../../generated/l10n/bull_ui_localizations.dart';
import '../data_display/bull_value_viewer.dart';
import '../data_display/copy_with_feedback.dart';
import '../data_display/offset_underline.dart';
import '../inputs/input_frame.dart' show InputFrameLinkAlignment;
import '../layout/known_intrinsic_height.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';
import '../theme/bull_typography.dart';

/// A value action whose underline is painted independently of the glyphs.
final class BullTextLink extends StatelessWidget {
  final String text;
  final Widget? textWidget;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final String? onLongPressHint;

  /// Full value copied to the clipboard on long press when [onLongPress] is
  /// omitted and this value is non-empty.
  final String? copyValue;

  /// Toast message shown after copying [copyValue]. Falls back to the kit's
  /// localized copied message when omitted or empty.
  final String? copiedMessage;
  final String? semanticsLabel;
  final TextAlign textAlign;

  /// Optional typography; the link foreground is always the theme link color.
  final TextStyle? textStyle;

  /// Draws the text bold, as the prototype's standalone `.link` actions
  /// ("Change default wallets").
  final bool bold;

  /// Draws the text in capitals (prototype `.link`); the spoken name keeps
  /// its case.
  final bool uppercase;

  /// Keeps an identifier on one line: when [text] does not fit, its middle
  /// gives way to "…" so both ends stay readable. It is spoken whole.
  final bool oneLine;

  /// Draws the text at caption size, for a dense row such as a coin's.
  final bool small;

  const BullTextLink({
    super.key,
    required this.text,
    this.textWidget,
    required this.onTap,
    this.onLongPress,
    this.onLongPressHint,
    this.copyValue,
    this.copiedMessage,
    this.semanticsLabel,
    this.textAlign = TextAlign.start,
    this.textStyle,
    this.bold = false,
    this.uppercase = false,
    this.oneLine = false,
    this.small = false,
  }) : assert(textWidget == null || (!uppercase && !oneLine));

  String _copiedMessage(BuildContext context) {
    final custom = copiedMessage;
    if (custom != null && custom.isNotEmpty) return custom;
    return Localizations.of<BullUiLocalizations>(
          context,
          BullUiLocalizations,
        )?.copiedToClipboard ??
        lookupBullUiLocalizations(const Locale('en')).copiedToClipboard;
  }

  Widget _oneLineText(
    BuildContext context,
    String text,
    TextStyle style,
    Widget Function(String) buildText,
  ) {
    final resolvedStyle = DefaultTextStyle.of(context).style.merge(style);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final locale = Localizations.maybeLocaleOf(context);
    final line = text.replaceAll(RegExp(r'[\r\n]+'), ' ');
    final probe = TextPainter(
      text: TextSpan(text: line, style: resolvedStyle),
      textDirection: direction,
      textScaler: scaler,
      locale: locale,
      maxLines: 1,
    )..layout();
    final height = probe.height;
    final width = probe.width;
    probe.dispose();
    return KnownIntrinsicHeight(
      height: height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final available = constraints.maxWidth;
          if (width <= available) return buildText(line);
          final painter = TextPainter(
            textDirection: direction,
            textScaler: scaler,
            locale: locale,
            maxLines: 1,
          );
          double measure(String value, TextStyle _) {
            painter.text = TextSpan(text: value, style: resolvedStyle);
            painter.layout();
            return painter.width;
          }

          try {
            final graphemes = line.characters;
            final singleCodeUnits = graphemes.length == line.length;
            if (singleCodeUnits) {
              final fitted = BullValueViewer.fitToWidth(
                line,
                resolvedStyle,
                available,
                measure: measure,
              );
              if (measure(fitted, resolvedStyle) <= available) {
                return buildText(fitted);
              }
            }
            // Handle grapheme clusters and widths below the regular five-character floor.
            final half = (graphemes.length - 1) ~/ 2;
            final firstKeep = singleCodeUnits && half > 4 ? 4 : half;
            for (var keep = firstKeep; keep > 0; keep--) {
              final fitted =
                  '${graphemes.take(keep)}…${graphemes.takeLast(keep)}';
              if (measure(fitted, resolvedStyle) <= available) {
                return buildText(fitted);
              }
            }
            return buildText(
              measure('…', resolvedStyle) <= available ? '…' : '',
            );
          } finally {
            painter.dispose();
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final color = context.bull.primaryText;
    final horizontal = switch (textAlign) {
      TextAlign.right => Alignment.centerRight,
      TextAlign.left => Alignment.centerLeft,
      TextAlign.end => AlignmentDirectional.centerEnd,
      TextAlign.center => Alignment.center,
      _ => AlignmentDirectional.centerStart,
    };
    final vertical = InputFrameLinkAlignment.maybeOf(context);
    final alignment = vertical == null
        ? horizontal
        : Alignment(horizontal.resolve(Directionality.of(context)).x, vertical);
    final customHint = onLongPressHint;
    final resolvedCustomHint = customHint != null && customHint.isNotEmpty
        ? customHint
        : null;
    final VoidCallback? effectiveOnLongPress;
    final String? effectiveOnLongPressHint;
    if (onLongPress case final customLongPress?) {
      effectiveOnLongPress = customLongPress;
      effectiveOnLongPressHint = resolvedCustomHint;
    } else if (copyValue case final value? when value.isNotEmpty) {
      effectiveOnLongPress = () =>
          copyWithFeedback(context, value, _copiedMessage(context));
      effectiveOnLongPressHint =
          resolvedCustomHint ??
          Localizations.of<MaterialLocalizations>(
            context,
            MaterialLocalizations,
          )?.copyButtonLabel;
    } else {
      effectiveOnLongPress = null;
      effectiveOnLongPressHint = null;
    }
    final shown = uppercase ? text.toUpperCase() : text;
    // Uppercase is the prototype's `.link`: the small tracked section label,
    // not body text.
    final typography =
        textStyle ??
        (uppercase
            ? context.bullType.sectionLabel
            : small
            ? context.bullType.caption
            : context.bullType.body);
    final style = typography.copyWith(
      color: typography.foreground == null ? color : null,
      foreground: typography.foreground == null
          ? null
          : (Paint()..color = color),
      fontWeight: bold ? FontWeight.w700 : null,
    );
    Widget underlined(String value) => OffsetUnderline(
      text: value,
      style: style,
      color: color,
      textAlign: textAlign,
    );
    return Semantics(
      // Its own node: without a boundary the link merges into a surrounding
      // row or table, which then announces as a single button.
      container: true,
      label: semanticsLabel ?? text,
      button: true,
      enabled: true,
      onTap: onTap,
      onLongPress: effectiveOnLongPress,
      onLongPressHint: effectiveOnLongPressHint,
      customSemanticsActions:
          effectiveOnLongPress != null && effectiveOnLongPressHint != null
          ? {
              CustomSemanticsAction(label: effectiveOnLongPressHint):
                  effectiveOnLongPress,
            }
          : null,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          onLongPress: effectiveOnLongPress,
          excludeFromSemantics: true,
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
                child: textWidget != null
                    ? DefaultTextStyle.merge(
                        style: style.copyWith(
                          decoration: TextDecoration.underline,
                          decorationColor: color,
                        ),
                        textAlign: textAlign,
                        child: textWidget ?? const SizedBox.shrink(),
                      )
                    : oneLine
                    ? _oneLineText(context, shown, style, underlined)
                    : underlined(shown),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

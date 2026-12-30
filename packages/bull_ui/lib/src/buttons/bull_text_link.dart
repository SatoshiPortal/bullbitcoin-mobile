import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:material_ui/material_ui.dart';

import '../../generated/l10n/bull_ui_localizations.dart';
import '../data_display/bull_status_block.dart';
import '../data_display/bull_value_viewer.dart';
import '../data_display/copy_with_feedback.dart';
import '../data_display/offset_underline.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';
import '../theme/bull_typography.dart';

/// A value action whose underline is painted independently of the glyphs.
final class BullTextLink extends StatelessWidget {
  final String text;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final String? onLongPressHint;

  /// Full value copied to the clipboard on long press when [onLongPress] is
  /// omitted and this value is non-empty.
  final String? copyValue;

  /// Toast message shown after copying [copyValue]. Falls back to the kit's
  /// localized copied message when omitted or empty.
  final String? copiedMessage;
  final BullStatusTone? tone;
  final String? semanticsLabel;
  final TextAlign textAlign;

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
    required this.onTap,
    this.onLongPress,
    this.onLongPressHint,
    this.copyValue,
    this.copiedMessage,
    this.tone,
    this.semanticsLabel,
    this.textAlign = TextAlign.start,
    this.bold = false,
    this.uppercase = false,
    this.oneLine = false,
    this.small = false,
  });

  String _copiedMessage(BuildContext context) {
    final custom = copiedMessage;
    if (custom != null && custom.isNotEmpty) return custom;
    return Localizations.of<BullUiLocalizations>(
          context,
          BullUiLocalizations,
        )?.copiedToClipboard ??
        lookupBullUiLocalizations(const Locale('en')).copiedToClipboard;
  }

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
    final style =
        (uppercase
                ? context.bullType.sectionLabel
                : small
                ? context.bullType.caption
                : context.bullType.body)
            .copyWith(color: color, fontWeight: bold ? FontWeight.w700 : null);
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
                child: oneLine
                    ? LayoutBuilder(
                        builder: (context, constraints) {
                          // Measured unscaled, so the width shrinks by the
                          // text scale.
                          final scale = MediaQuery.textScalerOf(context)
                              .scale(1);
                          return underlined(
                            BullValueViewer.fitToWidth(
                              shown,
                              style,
                              constraints.maxWidth / scale,
                            ),
                          );
                        },
                      )
                    : underlined(shown),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

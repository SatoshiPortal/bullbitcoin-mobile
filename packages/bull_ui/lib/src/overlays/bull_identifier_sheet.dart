import 'package:material_ui/material_ui.dart';

import '../buttons/bull_action_stack.dart';
import '../data_display/copy_with_feedback.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';
import '../theme/bull_typography.dart';
import 'bull_bottom_sheet.dart';
import 'bull_sheet_content.dart';

/// Full identifier and its available actions.
final class BullIdentifierSheet extends StatelessWidget {
  final String title;
  final String value;
  final String copyLabel;
  final String copiedMessage;
  final String? explorerLabel;
  final VoidCallback? onExplorer;
  final String? shareLabel;
  final VoidCallback? onShare;
  final bool splitTransactionId;

  /// Closes the sheet once Copy has put the value on the clipboard.
  final bool closeOnCopy;

  const BullIdentifierSheet({
    super.key,
    required this.title,
    required this.value,
    required this.copyLabel,
    required this.copiedMessage,
    this.explorerLabel,
    this.onExplorer,
    this.shareLabel,
    this.onShare,
    this.splitTransactionId = false,
    this.closeOnCopy = false,
  }) : assert((explorerLabel == null) == (onExplorer == null)),
       assert((shareLabel == null) == (onShare == null));

  static Future<void> show(
    BuildContext context, {
    required String title,
    required String value,
    required String copyLabel,
    required String copiedMessage,
    bool splitTransactionId = false,
    String? shareLabel,
    VoidCallback? onShare,
    String? explorerLabel,
    VoidCallback? onExplorer,
  }) => BullBottomSheet.show<void>(
    context: context,
    child: BullIdentifierSheet(
      title: title,
      value: value,
      copyLabel: copyLabel,
      copiedMessage: copiedMessage,
      splitTransactionId: splitTransactionId,
      shareLabel: shareLabel,
      onShare: onShare,
      explorerLabel: explorerLabel,
      onExplorer: onExplorer,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final style = context.bullType.identifier.copyWith(
      color: context.bull.text,
    );
    final text = SelectableText(
      value,
      semanticsLabel: value,
      textAlign: TextAlign.left,
      textDirection: TextDirection.ltr,
      style: style,
    );
    return BullSheetContent(
      title: title,
      body: Padding(
        padding: const EdgeInsets.only(
          top: BullSpacing.xs,
          bottom: BullSpacing.sm,
        ),
        child: splitTransactionId && value.length == 64
            ? Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: _halfIdWidth(context, style),
                  child: text,
                ),
              )
            : text,
      ),
      footer: BullActionStack(
        primary: BullStackAction(
          label: copyLabel,
          onPressed: () {
            // The copied message lives on the root overlay, so it outlasts
            // the sheet.
            copyWithFeedback(context, value, copiedMessage);
            if (closeOnCopy) Navigator.of(context).pop();
          },
          icon: Icons.copy_outlined,
        ),
        secondary: [
          if (explorerLabel case final label? when onExplorer != null)
            BullStackAction(
              label: label,
              onPressed: onExplorer,
              icon: Icons.open_in_new,
            ),
          if (shareLabel case final label? when onShare != null)
            BullStackAction(
              label: label,
              onPressed: onShare,
              icon: Icons.ios_share,
            ),
        ],
      ),
    );
  }

  double _halfIdWidth(BuildContext context, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(
        text: value.substring(0, 32),
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    )..layout();
    // Leave space for SelectableText's caret so the final glyph still fits.
    final width = painter.width + BullSpacing.xxs;
    painter.dispose();
    return width;
  }
}

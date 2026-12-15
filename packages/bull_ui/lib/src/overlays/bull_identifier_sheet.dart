import 'package:material_ui/material_ui.dart';

import '../buttons/bull_action_stack.dart';
import '../data_display/copy_with_feedback.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';
import '../theme/bull_typography.dart';
import 'bull_bottom_sheet.dart';
import 'bull_sheet_content.dart';

/// Full identifier and its available actions. Open with [BullBottomSheet.show].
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
  }) : assert((explorerLabel == null) == (onExplorer == null)),
       assert((shareLabel == null) == (onShare == null));

  @override
  Widget build(BuildContext context) {
    final full = splitTransactionId && value.length == 64
        ? '${value.substring(0, 32)}\n${value.substring(32)}'
        : value;
    return BullSheetContent(
      title: title,
      body: Padding(
        padding: const EdgeInsets.only(
          top: BullSpacing.xs,
          bottom: BullSpacing.sm,
        ),
        child: SelectableText(
          full,
          semanticsLabel: value,
          textAlign: TextAlign.left,
          textDirection: TextDirection.ltr,
          style: context.bullType.identifier.copyWith(color: context.bull.text),
        ),
      ),
      footer: BullActionStack(
        primary: BullStackAction(
          label: copyLabel,
          onPressed: () => copyWithFeedback(context, value, copiedMessage),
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
}

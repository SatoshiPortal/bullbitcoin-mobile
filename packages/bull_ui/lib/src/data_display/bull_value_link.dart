import 'package:material_ui/material_ui.dart';

import '../buttons/bull_text_link.dart';
import '../layout/gap.dart';
import '../overlays/bull_bottom_sheet.dart';
import '../overlays/bull_sheet_content.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';
import '../theme/bull_typography.dart';
import 'bull_list_group.dart';
import 'copy_with_feedback.dart';

/// An action the owning screen already offers for a value.
final class BullValueAction {
  final String label;
  final VoidCallback onPressed;
  final bool destructive;

  const BullValueAction({
    required this.label,
    required this.onPressed,
    this.destructive = false,
  });
}

/// A single-line link to a full value. Tap opens the details; long press copies.
///
/// Use for public values, not for secrets or other content excluded from semantics.
final class BullValueLink extends StatelessWidget {
  final String value;

  /// Localized name of the value, without the value itself.
  final String semanticsLabel;
  final String copyLabel;
  final String copiedMessage;
  final String? sheetTitle;
  final String? displayValue;
  final List<BullValueAction> actions;

  /// Resolves additional actions on tap when their availability is not known
  /// synchronously. Long-press copying does not wait for it.
  final Future<List<BullValueAction>> Function()? loadActions;
  final TextAlign textAlign;
  final TextStyle? textStyle;

  /// Allows a full address to wrap where the parent must show it inline.
  final bool wrap;
  final bool small;

  const BullValueLink({
    super.key,
    required this.value,
    required this.semanticsLabel,
    required this.copyLabel,
    required this.copiedMessage,
    this.sheetTitle,
    this.displayValue,
    this.actions = const [],
    this.loadActions,
    this.textAlign = TextAlign.start,
    this.textStyle,
    this.wrap = false,
    this.small = false,
  });

  Future<void> _open(BuildContext context) async {
    final loader = loadActions;
    final available = loader == null
        ? actions
        : [...actions, ...await loader()];
    if (!context.mounted) return;
    await BullValueSheet.show(
      context,
      title: sheetTitle ?? semanticsLabel,
      value: value,
      copyLabel: copyLabel,
      copiedMessage: copiedMessage,
      actions: available,
    );
  }

  @override
  Widget build(BuildContext context) => BullTextLink(
    text: displayValue ?? value,
    oneLine: !wrap,
    semanticsLabel: semanticsLabel.isEmpty ? value : '$semanticsLabel, $value',
    textAlign: textAlign,
    textStyle: textStyle,
    small: small,
    copyValue: value,
    copiedMessage: copiedMessage,
    onLongPressHint: copyLabel,
    onTap: () => _open(context),
  );
}

/// The sheet used by [BullValueLink], also usable by other entry points such
/// as a receive QR card. Only for values safe to expose to accessibility.
final class BullValueSheet extends StatelessWidget {
  final String title;
  final String value;
  final String copyLabel;
  final String copiedMessage;
  final List<BullValueAction> actions;

  const BullValueSheet({
    super.key,
    required this.title,
    required this.value,
    required this.copyLabel,
    required this.copiedMessage,
    this.actions = const [],
  });

  static Future<void> show(
    BuildContext context, {
    required String title,
    required String value,
    required String copyLabel,
    required String copiedMessage,
    List<BullValueAction> actions = const [],
  }) => BullBottomSheet.show<void>(
    context: context,
    child: BullValueSheet(
      title: title,
      value: value,
      copyLabel: copyLabel,
      copiedMessage: copiedMessage,
      actions: [
        for (final action in actions)
          BullValueAction(
            label: action.label,
            destructive: action.destructive,
            onPressed: () {
              if (context.mounted) action.onPressed();
            },
          ),
      ],
    ),
  );

  Future<void> _runAfterDismissal(
    BuildContext context,
    VoidCallback action,
  ) async {
    final route = ModalRoute.of(context);
    Navigator.pop(context);
    await route?.completed;
    action();
  }

  @override
  Widget build(BuildContext context) => BullSheetContent(
    title: title,
    namesRoute: true,
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Gap(BullSpacing.sm),
        SelectableText(value, style: context.bullType.identifier),
        const Gap(BullSpacing.md),
        BullListGroup(
          children: [
            for (final action in actions)
              BullListRow(
                title: action.label,
                titleColor: action.destructive ? context.bull.error : null,
                showChevron: false,
                density: BullListRowDensity.compact,
                onTap: () => _runAfterDismissal(context, action.onPressed),
              ),
            BullListRow(
              title: copyLabel,
              showChevron: false,
              density: BullListRowDensity.compact,
              onTap: () {
                copyWithFeedback(context, value, copiedMessage);
                Navigator.pop(context);
              },
            ),
          ],
        ),
      ],
    ),
  );
}

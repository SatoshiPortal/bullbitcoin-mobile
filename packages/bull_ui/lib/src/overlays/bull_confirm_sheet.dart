import 'package:bull_ui/src/buttons/bull_button.dart';
import 'package:bull_ui/src/layout/gap.dart';
import 'package:bull_ui/src/overlays/bull_bottom_sheet.dart';
import 'package:bull_ui/src/overlays/bull_sheet_content.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:material_ui/material_ui.dart';

/// Standardised confirmation bottom sheet using [BullBottomSheet] and
/// [BullSheetContent].
///
/// Cancel, the header close button, swiping down, and tapping the scrim all
/// dismiss the sheet without confirming, so [show] completes with `false`.
final class BullConfirmSheet extends StatelessWidget {
  final String title;
  final String message;
  final String cancelLabel;
  final String confirmLabel;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  const BullConfirmSheet({
    super.key,
    required this.title,
    required this.message,
    required this.cancelLabel,
    required this.confirmLabel,
    required this.onCancel,
    required this.onConfirm,
  });

  /// Presents a [BullConfirmSheet] inside a [BullBottomSheet] route and
  /// completes with `true` only when the user confirms; cancelling or
  /// dismissing it completes with `false`. With [isDismissible] false, a tap
  /// on the scrim does not close it.
  static Future<bool> show({
    required BuildContext context,
    required String title,
    required String message,
    required String cancelLabel,
    required String confirmLabel,
    bool isDismissible = true,
  }) async {
    final confirmed = await BullBottomSheet.show<bool>(
      context: context,
      isDismissible: isDismissible,
      child: Builder(
        builder: (sheetContext) => BullConfirmSheet(
          title: title,
          message: message,
          cancelLabel: cancelLabel,
          confirmLabel: confirmLabel,
          onCancel: () => Navigator.of(sheetContext).pop(false),
          onConfirm: () => Navigator.of(sheetContext).pop(true),
        ),
      ),
    );
    return confirmed ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return BullSheetContent(
      title: title,
      namesRoute: true,
      body: Padding(
        padding: const EdgeInsets.only(bottom: BullSpacing.lg),
        child: Text(
          message,
          style: context.bullType.body.copyWith(color: colors.textSecondary),
        ),
      ),
      footer: Row(
        children: [
          Expanded(
            child: BullButton.secondary(
              size: BullButtonSize.small,
              label: cancelLabel,
              uppercase: true,
              onPressed: onCancel,
            ),
          ),
          const Gap(BullSpacing.sm),
          Expanded(
            child: BullButton.primary(
              size: BullButtonSize.small,
              label: confirmLabel,
              uppercase: true,
              onPressed: onConfirm,
            ),
          ),
        ],
      ),
    );
  }
}

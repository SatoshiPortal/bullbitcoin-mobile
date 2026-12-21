import 'package:bull_ui/src/buttons/bull_button.dart';
import 'package:bull_ui/src/layout/gap.dart';
import 'package:bull_ui/src/overlays/bull_dialog.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:material_ui/material_ui.dart';

/// Yes/no confirmation in the kit's [BullDialog] shell: a title, a message and
/// a secondary cancel button and a primary confirmation button.
///
/// The kit has no localisation, so every label comes translated from the
/// caller.
class BullConfirmDialog extends StatelessWidget {
  const BullConfirmDialog({
    super.key,
    required this.title,
    required this.message,
    required this.confirmLabel,
    required this.cancelLabel,
  });

  final String title;
  final String message;
  final String confirmLabel;
  final String cancelLabel;

  /// Shows the dialog and completes with `true` only when the user confirms;
  /// cancelling or dismissing it completes with `false`. With [isDismissible]
  /// false, a tap outside the dialog does not close it.
  static Future<bool> show(
    BuildContext context, {
    required String title,
    required String message,
    required String confirmLabel,
    required String cancelLabel,
    bool isDismissible = true,
  }) async {
    final confirmed = await BullDialog.show<bool>(
      context: context,
      isDismissible: isDismissible,
      builder: (_) => BullConfirmDialog(
        title: title,
        message: message,
        confirmLabel: confirmLabel,
        cancelLabel: cancelLabel,
      ),
    );
    return confirmed ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final type = context.bullType;
    // As AlertDialog does: the dialog scopes its own route and its title
    // names it, so a screen reader announces the title when it opens.
    return Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            namesRoute: true,
            container: true,
            // Prototype `.dialog .h2`: the display face at 30.
            child: Text(
              title,
              style: type.sheetTitle.copyWith(color: colors.text),
            ),
          ),
          const Gap(BullSpacing.sm),
          Text(message, style: type.body.copyWith(color: colors.textSecondary)),
          const Gap(20),
          LayoutBuilder(
            builder: (context, constraints) {
              final labelStyle = type.label.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: BullSizes.buttonTracking,
              );
              final textScaler = MediaQuery.textScalerOf(context);
              final textDirection = Directionality.of(context);
              double measure(String label) {
                final painter = TextPainter(
                  text: TextSpan(text: label.toUpperCase(), style: labelStyle),
                  maxLines: 1,
                  textDirection: textDirection,
                  textScaler: textScaler,
                )..layout();
                return painter.width;
              }

              const gap = 10.0;
              // Horizontal padding (16 * 2) plus border/rounding margin.
              const buttonChromeWidth = 36.0;
              final availablePerButton =
                  (constraints.maxWidth - gap) / 2 - buttonChromeWidth;
              final fitsSideBySide =
                  availablePerButton > 0 &&
                  measure(cancelLabel) <= availablePerButton &&
                  measure(confirmLabel) <= availablePerButton;

              if (fitsSideBySide) {
                return Row(
                  children: [
                    Expanded(
                      child: BullButton.secondary(
                        label: cancelLabel,
                        uppercase: true,
                        onPressed: () => Navigator.of(context).pop(false),
                      ),
                    ),
                    const Gap(gap),
                    Expanded(
                      child: BullButton.primary(
                        label: confirmLabel,
                        uppercase: true,
                        onPressed: () => Navigator.of(context).pop(true),
                      ),
                    ),
                  ],
                );
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  BullButton.primary(
                    label: confirmLabel,
                    uppercase: true,
                    wrapLabel: true,
                    onPressed: () => Navigator.of(context).pop(true),
                  ),
                  const Gap(gap),
                  BullButton.secondary(
                    label: cancelLabel,
                    uppercase: true,
                    wrapLabel: true,
                    onPressed: () => Navigator.of(context).pop(false),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

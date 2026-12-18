import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show WidgetBuilder;

/// Freeze confirmation modal (prototype `wa-freeze`). Title, explanatory body, an
/// optional [BullInfoBar] warning when freezing would drop the spendable
/// balance to zero, and Cancel / Freeze buttons. Outcome is delivered via the
/// [onCancel] / [onConfirm] callbacks — [BullDialog.show] returns no value.
class FreezeConfirmDialog extends StatelessWidget {
  const FreezeConfirmDialog({
    super.key,
    required this.title,
    required this.body,
    required this.warning,
    required this.cancelLabel,
    required this.confirmLabel,
    required this.onCancel,
    required this.onConfirm,
  });

  final String title;
  final String body;
  final String? warning;
  final String cancelLabel;
  final String confirmLabel;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  static Future<void> show(
    BuildContext context, {
    required WidgetBuilder builder,
  }) => BullDialog.show<void>(context: context, builder: builder);

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final warning = this.warning;

    // Prototype `wa-freeze`: the shared dialog shell, Freeze in ink.
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          namesRoute: true,
          header: true,
          child: Text(
            title,
            style: context.bullType.sheetTitle.copyWith(color: colors.text),
          ),
        ),
        const Gap(BullSpacing.sm),
        Text(
          body,
          style: context.bullType.body.copyWith(color: colors.textSecondary),
        ),
        if (warning != null) ...[
          const Gap(16),
          BullInfoBar(message: warning, tone: BullInfoTone.warning),
        ],
        const Gap(20),
        Row(
          children: [
            Expanded(
              child: BullButton.secondary(
                label: cancelLabel,
                uppercase: true,
                onPressed: onCancel,
              ),
            ),
            const Gap(10),
            Expanded(
              child: BullButton.ink(
                label: confirmLabel,
                uppercase: true,
                onPressed: onConfirm,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

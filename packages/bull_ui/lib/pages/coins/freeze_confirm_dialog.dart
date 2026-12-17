import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show WidgetBuilder;

/// Freeze confirmation modal (§14). Snowflake header, explanatory body, an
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

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.info.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: BullIcon(BullIcons.acUnit, size: 22, color: colors.info),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Semantics(
                namesRoute: true,
                header: true,
                child: Text(
                  title,
                  style: context.bullType.body.copyWith(
                    fontWeight: FontWeight.w700,
                    color: colors.text,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          body,
          style: context.bullType.label.copyWith(
            fontWeight: FontWeight.w400,
            color: colors.textMuted,
          ),
        ),
        if (warning != null) ...[
          const SizedBox(height: 16),
          BullInfoBar(message: warning, tone: BullInfoTone.warning),
        ],
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: BullButton.secondary(
                label: cancelLabel,
                onPressed: onCancel,
                height: 48,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: BullButton.primary(
                label: confirmLabel,
                onPressed: onConfirm,
                height: 48,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

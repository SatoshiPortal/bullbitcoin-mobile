import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show Builder, WidgetBuilder;

/// Confirms deletion of an imported wallet. The caller owns the actual delete.
class WalletDeletionSheet extends StatelessWidget {
  const WalletDeletionSheet({
    super.key,
    required this.title,
    required this.message,
    required this.deleteLabel,
    required this.cancelLabel,
    required this.onConfirm,
  });

  final String title;
  final String message;
  final String deleteLabel;
  final String cancelLabel;
  final VoidCallback onConfirm;

  static Future<void> show(
    BuildContext context, {
    required WidgetBuilder builder,
  }) => BullBottomSheet.show<void>(
    context: context,
    child: Builder(builder: builder),
  );

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final text = context.bullType;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Gap(24),
            BullIcon(BullIcons.deleteOutline, size: 36, color: colors.error),
            const Gap(16),
            Text(
              title,
              style: text.subtitle
                  .copyWith(fontWeight: FontWeight.w400)
                  .copyWith(fontWeight: FontWeight.bold, color: colors.text),
              textAlign: TextAlign.center,
            ),
            const Gap(8),
            Text(
              message,
              style: text.body.copyWith(color: colors.text),
              textAlign: TextAlign.center,
            ),
            const Gap(24),
            BullButton.primary(
              label: deleteLabel,
              onPressed: () {
                Navigator.of(context).pop();
                onConfirm();
              },
            ),
            const Gap(12),
            BullButton.secondary(
              label: cancelLabel,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}

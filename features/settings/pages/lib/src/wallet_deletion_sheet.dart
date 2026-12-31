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

    return BullSheetContent(
      title: title,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Gap(BullSpacing.sm),
          BullIcon(BullIcons.deleteOutline, size: 36, color: colors.error),
          const Gap(BullSpacing.md),
          Text(
            message,
            style: text.body.copyWith(color: colors.text),
            textAlign: TextAlign.center,
          ),
        ],
      ),
      footerSpacing: BullSpacing.md,
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullButton.primary(
            label: deleteLabel,
            onPressed: () {
              Navigator.of(context).pop();
              onConfirm();
            },
          ),
          const Gap(BullSpacing.sm),
          BullButton.secondary(
            label: cancelLabel,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}

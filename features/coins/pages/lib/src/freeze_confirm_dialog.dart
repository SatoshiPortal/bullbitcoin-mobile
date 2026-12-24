import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show WidgetBuilder;

import '../generated/l10n/coins_localizations.dart';

/// Freeze confirmation modal (prototype `wa-freeze`). Title, explanatory body, an
/// optional [BullInfoBar] warning when freezing would drop the spendable
/// balance to zero, and Cancel / Freeze buttons. Outcome is delivered via the
/// [onCancel] / [onConfirm] callbacks — [BullDialog.show] returns no value.
class FreezeConfirmDialog extends StatelessWidget {
  const FreezeConfirmDialog({
    super.key,
    required this.count,
    required this.leavesNothingSpendable,
    required this.onCancel,
    required this.onConfirm,
  });

  final int count;
  final bool leavesNothingSpendable;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  static Future<void> show(
    BuildContext context, {
    required WidgetBuilder builder,
  }) => BullDialog.show<void>(context: context, builder: builder);

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final loc = CoinsLocalizations.of(context);
    final warning = leavesNothingSpendable ? loc.coinsFreezeZeroWarning : null;

    // Prototype `wa-freeze`: the shared dialog shell, Freeze in ink.
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          namesRoute: true,
          header: true,
          child: Text(
            loc.coinsFreezeConfirmTitle(count),
            style: context.bullType.sheetTitle.copyWith(color: colors.text),
          ),
        ),
        const Gap(BullSpacing.sm),
        Text(
          loc.coinsFreezeConfirmBody,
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
                label: loc.coinsCancel,
                uppercase: true,
                onPressed: onCancel,
              ),
            ),
            const Gap(10),
            Expanded(
              child: BullButton.ink(
                label: loc.coinsFreeze,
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

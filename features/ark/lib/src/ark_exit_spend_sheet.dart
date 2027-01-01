import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';

/// Asks before a payment that spends VTXOs being exited, which cancels their exit.
class ArkExitSpendSheet extends StatelessWidget {
  const ArkExitSpendSheet({super.key});

  /// Whether the user still wants to send.
  static Future<bool> confirm(BuildContext context) async =>
      await BullBottomSheet.show<bool>(
        context: context,
        child: const ArkExitSpendSheet(),
      ) ==
      true;

  @override
  Widget build(BuildContext context) {
    final l10n = arkLocalizationsOf(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(BullSpacing.md),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            namesRoute: true,
            child: BullText(
              l10n.paymentCancelsExitTitle,
              role: BullTextRole.subtitle,
              fontWeight: FontWeight.w700,
            ),
          ),
          const Gap(BullSpacing.md),
          BullText(l10n.paymentCancelsExit, role: BullTextRole.body),
          const Gap(BullSpacing.sm),
          BullText(
            l10n.emergencyOnlyBody,
            role: BullTextRole.body,
            color: context.bull.textMuted,
          ),
          const Gap(BullSpacing.lg),
          BullButton.primary(
            label: l10n.paymentSendAnyway,
            uppercase: true,
            onPressed: () => Navigator.pop(context, true),
          ),
          const Gap(BullSpacing.xs),
          BullButton.secondary(
            label: l10n.cancel,
            uppercase: true,
            onPressed: () => Navigator.pop(context, false),
          ),
        ],
      ),
    );
  }
}

import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';

enum ArkExitOnlineChoice { renew, proceed }

/// Says, before an emergency exit starts while the Ark server answers, that none is needed.
class ArkExitOnlineSheet extends StatelessWidget {
  /// Whether there are several VTXOs to renew into one first.
  final bool canRenew;
  const ArkExitOnlineSheet({super.key, required this.canRenew});

  /// What the user picked; null when they gave up on the exit.
  static Future<ArkExitOnlineChoice?> show(
    BuildContext context, {
    required bool canRenew,
  }) => BullBottomSheet.show<ArkExitOnlineChoice>(
    context: context,
    child: ArkExitOnlineSheet(canRenew: canRenew),
  );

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
              l10n.exitOnlineTitle,
              role: BullTextRole.subtitle,
              fontWeight: FontWeight.w700,
            ),
          ),
          const Gap(BullSpacing.md),
          BullText(l10n.exitOnlineNotNeeded, role: BullTextRole.body),
          const Gap(BullSpacing.sm),
          BullText(l10n.exitOnlineCost, role: BullTextRole.body),
          const Gap(BullSpacing.sm),
          BullText(
            canRenew
                ? '${l10n.exitOnlineTesting} ${l10n.exitOnlineRenewFirst}'
                : l10n.exitOnlineTesting,
            role: BullTextRole.body,
            color: context.bull.textMuted,
          ),
          const Gap(BullSpacing.lg),
          if (canRenew) ...[
            BullButton.primary(
              label: l10n.exitOnlineRenew,
              uppercase: true,
              onPressed: () =>
                  Navigator.pop(context, ArkExitOnlineChoice.renew),
            ),
            const Gap(BullSpacing.xs),
          ],
          BullButton.secondary(
            label: l10n.exitOnlineContinue,
            uppercase: true,
            onPressed: () =>
                Navigator.pop(context, ArkExitOnlineChoice.proceed),
          ),
          const Gap(BullSpacing.xs),
          BullButton.secondary(
            label: l10n.cancel,
            uppercase: true,
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }
}

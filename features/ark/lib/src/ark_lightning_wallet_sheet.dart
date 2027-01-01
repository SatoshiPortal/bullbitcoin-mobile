import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';

import 'domain/ark_lightning_wallet.dart';

/// Picks the wallet that receives Lightning payments.
class ArkLightningWalletSheet extends StatelessWidget {
  final ArkLightningWallet? selected;
  const ArkLightningWalletSheet({super.key, this.selected});

  /// Saves and returns the pick; null when the sheet is dismissed.
  static Future<ArkLightningWallet?> show(
    BuildContext context,
    ArkLightningChoice choice,
  ) async {
    final picked = await BullBottomSheet.show<String>(
      context: context,
      child: ArkLightningWalletSheet(selected: choice.wallet),
    );
    final wallet = ArkLightningWallet.values.asNameMap()[picked];
    if (wallet != null) await choice.save(wallet);
    return wallet;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = arkLocalizationsOf(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(BullSpacing.page),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              namesRoute: true,
              child: BullText(
                l10n.arkLightningWalletTitle,
                style: context.bullType.sheetTitle,
              ),
            ),
            const Gap(BullSpacing.xs),
            BullText(
              l10n.arkLightningWalletDescription,
              role: BullTextRole.body,
              color: context.bull.textMuted,
            ),
            const Gap(BullSpacing.md),
            BullSelectableList(
              selectedValue: selected?.name ?? '',
              items: [
                BullSelectableListItem(
                  title: l10n.arkTitle,
                  subtitle1: l10n.arkLightningWalletArk,
                  value: ArkLightningWallet.ark.name,
                ),
                BullSelectableListItem(
                  title: l10n.arkLightningWalletLiquidTitle,
                  subtitle1: l10n.arkLightningWalletLiquid,
                  value: ArkLightningWallet.liquid.name,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

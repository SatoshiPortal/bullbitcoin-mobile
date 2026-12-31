import 'package:settings_pages/settings_pages.dart';

import 'domain/wallet_details_failure.dart';
import 'presentation/wallet_details_failure_l10n.dart';

import 'package:bull_ui/bull_ui.dart';

/// Wallet-deletion failure sheet, built on [BullBottomSheet] to match
/// [WalletDeletionConfirmationSheet].
class WalletDeletionFailedSheet extends StatelessWidget {
  const WalletDeletionFailedSheet({super.key, required this.failure});

  final WalletDetailsFailure failure;

  /// Present the sheet via [BullBottomSheet].
  static Future<void> show(
    BuildContext context, {
    required WalletDetailsFailure failure,
  }) {
    return BullBottomSheet.show<void>(
      context: context,
      child: WalletDeletionFailedSheet(failure: failure),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final loc = SettingsLocalizations.of(context);
    final text = context.bullType;
    final message = failure.toTranslated(context);

    return BullSheetContent(
      title: loc.walletDeletionFailedTitle,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Gap(BullSpacing.sm),
          BullIcon(BullIcons.errorOutline, size: 36, color: colors.error),
          const Gap(BullSpacing.md),
          Text(
            message,
            style: text.body.copyWith(color: colors.text),
            textAlign: TextAlign.center,
          ),
        ],
      ),
      footerSpacing: BullSpacing.md,
      footer: BullButton.primary(
        label: loc.walletDeletionFailedOkButton,
        onPressed: () => Navigator.of(context).pop(),
      ),
    );
  }
}

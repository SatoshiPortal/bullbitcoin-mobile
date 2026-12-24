import '../../generated/l10n/settings_localizations.dart';

import 'package:bull_ui/bull_ui.dart'
    show BuildContext, StatelessWidget, VoidCallback, Widget;
import 'package:settings_pages/settings_pages.dart' show WalletDeletionSheet;

/// Binds translated copy to the shared delete-wallet confirmation.
class WalletDeletionConfirmationSheet extends StatelessWidget {
  const WalletDeletionConfirmationSheet({super.key, required this.onConfirm});

  final VoidCallback onConfirm;

  static Future<void> show(
    BuildContext context, {
    required VoidCallback onConfirm,
  }) {
    return WalletDeletionSheet.show(
      context,
      builder: (_) => WalletDeletionConfirmationSheet(onConfirm: onConfirm),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = SettingsLocalizations.of(context);
    return WalletDeletionSheet(
      title: loc.walletDeletionConfirmationTitle,
      message: loc.walletDeletionConfirmationMessage,
      deleteLabel: loc.walletDeletionConfirmationDeleteButton,
      cancelLabel: loc.walletDeletionConfirmationCancelButton,
      onConfirm: onConfirm,
    );
  }
}

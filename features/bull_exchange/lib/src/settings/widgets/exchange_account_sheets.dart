import '../../exchange_l10n.dart';

import 'package:bull_ui/bull_ui.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeAccountDeletionSheet, ExchangeDeletionRequestedSheet;
import 'package:material_ui/material_ui.dart' show Builder;

abstract final class ExchangeAccountSheets {
  static Future<void> confirmDeletion(
    BuildContext context, {
    required Future<void> Function() onConfirm,
  }) => BullBottomSheet.show<void>(
    context: context,
    child: Builder(
      builder: (context) {
        final loc = context.loc;
        return ExchangeAccountDeletionSheet(
          title: loc.deleteAccountConfirmationTitle,
          description: loc.deleteAccountConfirmationDescription,
          cancelLabel: loc.deleteAccountConfirmationCancel,
          confirmLabel: loc.deleteAccountConfirmationDelete,
          onCancel: () => Navigator.of(context).pop(),
          onConfirm: () async {
            Navigator.of(context).pop();
            await onConfirm();
          },
        );
      },
    ),
  );

  static Future<void> showDeletionRequested(BuildContext context) {
    return BullBottomSheet.show<void>(
      context: context,
      isDismissible: false,
      child: Builder(
        builder: (context) {
          final loc = context.loc;
          return ExchangeDeletionRequestedSheet(
            title: loc.deleteAccountSuccessTitle,
            description: loc.deleteAccountSuccessDescription,
            closeLabel: loc.deleteAccountSuccessClose,
            onClose: () => Navigator.of(context).pop(),
          );
        },
      ),
    );
  }
}

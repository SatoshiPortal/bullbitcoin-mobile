import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeAccountDeletionSheet, ExchangeDeletionRequestedSheet;
import 'package:material_ui/material_ui.dart' show BuildContext;

abstract final class ExchangeAccountSheets {
  static Future<void> confirmDeletion(
    BuildContext context, {
    required Future<void> Function() onConfirm,
  }) => ExchangeAccountDeletionSheet.show(context, onConfirm: onConfirm);

  static Future<void> showDeletionRequested(BuildContext context) =>
      ExchangeDeletionRequestedSheet.show(context);
}

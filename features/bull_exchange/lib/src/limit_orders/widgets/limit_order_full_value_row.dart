import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_ui/bull_ui.dart';

/// A row whose value is too long to show whole (order number, payout
/// address): it shows the value shortened, opens it in full to verify, and
/// copies it on long press.
BullDetailsTableItem limitOrderFullValueRow(
  BuildContext context,
  String label,
  String value,
) {
  final loc = context.loc;
  return BullDetailsTableItem(
    label: label,
    mutedLabel: true,
    displayWidget: BullCopyValue(
      value: value,
      copyLabel: loc.copyDialogButton,
      copiedMessage: loc.copiedToClipboard,
      semanticsLabel: label,
      textAlign: TextAlign.end,
    ),
  );
}

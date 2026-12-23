import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_ui/bull_ui.dart';

/// A row whose value is too long to show whole (a payout address): it shows
/// the value shortened, opens it in full to verify, and copies it on long
/// press.
BullDetailsTableItem exchangeFullValueRow(
  BuildContext context,
  String label,
  String value,
) {
  final loc = context.loc;
  final short = bullShortIdentifier(value);
  return BullDetailsTableItem(
    label: label,
    mutedLabel: true,
    displayWidget: BullTextLink(
      text: short,
      textAlign: TextAlign.end,
      semanticsLabel: '$label: $short',
      copyValue: value,
      copiedMessage: loc.copiedToClipboard,
      onLongPressHint: loc.copyDialogButton,
      onTap: () => BullIdentifierSheet.show(
        context,
        title: label,
        value: value,
        copyLabel: loc.copyDialogButton,
        copiedMessage: loc.copiedToClipboard,
      ),
    ),
  );
}

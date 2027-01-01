import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/exchange_localizations.dart';

/// A row whose value is too long to show whole (a payout address): it shows
/// the value shortened, opens it in full to verify, and copies it on long
/// press.
BullDetailsTableItem exchangeFullValueRow(
  BuildContext context,
  String label,
  String value,
) {
  final loc = ExchangeLocalizations.of(context);
  return BullDetailsTableItem(
    label: label,
    mutedLabel: true,
    displayWidget: BullCopyValue(
      value: value,
      textAlign: TextAlign.end,
      semanticsLabel: label,
      copyLabel: loc.copyDialogButton,
      copiedMessage: loc.copiedToClipboard,
    ),
  );
}

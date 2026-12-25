import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/exchange_localizations.dart';

/// A row whose value is too long to show whole (a payout address): it shows
/// the value shortened, opens it in full to verify, and copies it on long
/// press.
BullDetailsTableItem exchangeFullValueRow(
  BuildContext context,
  String label,
  String value, {
  bool showLongPressHint = true,
}) {
  final loc = ExchangeLocalizations.of(context);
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
      onLongPressHint: showLongPressHint ? loc.copyDialogButton : null,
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

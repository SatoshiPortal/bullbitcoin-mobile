import 'package:bull_exchange/src/recipients/presentation/jurisdiction_l10n.dart';
import 'package:bull_exchange/src/recipients/presentation/payout_rail_l10n.dart';
import 'package:bull_exchange/src/recipients/public/recipient_view_model.dart';
import 'package:bull_ui/bull_ui.dart'
    show BuildContext, StatelessWidget, VoidCallback, Widget;
import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeRecipientDetailsContent;

/// Resolves the production recipient for the shared details body.
class RecipientDetailsContent extends StatelessWidget {
  final RecipientViewModel recipient;
  final VoidCallback? onUse;

  const RecipientDetailsContent({
    super.key,
    required this.recipient,
    required this.onUse,
  });

  @override
  Widget build(BuildContext context) => ExchangeRecipientDetailsContent(
    name: recipient.displayName,
    label: recipient.label,
    method: recipient.rail.label(context),
    accountFields: [
      for (final row in recipient.accountRows)
        (label: row.field.label(context), value: row.value),
    ],
    country: recipient.jurisdiction.label(context),
    onUse: onUse,
  );
}

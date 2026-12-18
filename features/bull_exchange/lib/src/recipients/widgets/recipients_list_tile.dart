import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_exchange/src/recipients/presentation/jurisdiction_l10n.dart';
import 'package:bull_exchange/src/recipients/presentation/payout_rail_l10n.dart';
import 'package:bull_exchange/src/recipients/public/recipient_view_model.dart';

class RecipientsListTile extends StatelessWidget {
  final RecipientViewModel recipient;
  final VoidCallback? onTap;
  final VoidCallback onDetails;

  const RecipientsListTile({
    super.key,
    required this.recipient,
    required this.onTap,
    required this.onDetails,
  });

  @override
  Widget build(BuildContext context) {
    // Prototype `ex-recipients`: the flag, the name, then the label, rail and
    // account in one muted line, with an info button to the details.
    final details = [
      if (recipient.label case final label? when label.isNotEmpty) label,
      recipient.rail.label(context),
      for (final row in recipient.accountRows)
        if (row.value.isNotEmpty) row.value,
    ].join(' · ');
    final name = recipient.displayName ?? '-';
    return BullListRow(
      leading: ExcludeSemantics(
        child: Text(recipient.jurisdiction.flag, style: context.bullType.title),
      ),
      title: name,
      subtitle: details,
      // The body picks the recipient and the info button opens its details:
      // two controls, each named.
      tapLabel: '$name\n$details',
      density: BullListRowDensity.tall,
      enabled: onTap != null,
      onTap: onTap,
      showChevron: false,
      trailing: BullFieldAction(
        icon: BullIcons.infoOutline,
        label: context.loc.recipientsShowDetails,
        onPressed: onDetails,
      ),
    );
  }
}

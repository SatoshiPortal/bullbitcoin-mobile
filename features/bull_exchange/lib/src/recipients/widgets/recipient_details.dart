import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/recipients/presentation/jurisdiction_l10n.dart';
import 'package:bull_exchange/src/recipients/presentation/payout_rail_l10n.dart';
import 'package:bull_exchange/src/recipients/public/recipient_view_model.dart';
import 'package:bull_ui/bull_ui.dart';

/// Prototype `ex-recipient-detail`: the name as a headline, the recipient's
/// fields with copyable account values, and the action that picks it.
class RecipientDetailsContent extends StatelessWidget {
  final RecipientViewModel recipient;
  final VoidCallback? onUse;

  const RecipientDetailsContent({
    super.key,
    required this.recipient,
    required this.onUse,
  });

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    final name = recipient.displayName;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (name != null) ...[
                  Text(name, style: context.bullType.pageTitle),
                  const Gap(BullSpacing.md),
                ],
                BullDetailsTable(
                  framed: false,
                  items: [
                    if (recipient.label case final label? when label.isNotEmpty)
                      BullDetailsTableItem(
                        label: loc.recipientsInfoLabel,
                        displayValue: label,
                      ),
                    BullDetailsTableItem(
                      label: loc.recipientsPayoutMethod,
                      displayValue: recipient.rail.label(context),
                    ),
                    for (final row in recipient.accountRows)
                      if (row.value.isNotEmpty)
                        BullDetailsTableItem(
                          label: row.field.label(context),
                          displayWidget: Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Flexible(
                                child: Text(
                                  row.value,
                                  textAlign: TextAlign.end,
                                  style: context.bullType.mono,
                                ),
                              ),
                              BullCopyAction(
                                label: loc.copyDialogButton,
                                onCopy: () => copyWithFeedback(
                                  context,
                                  row.value,
                                  loc.copiedToClipboard,
                                ),
                              ),
                            ],
                          ),
                        ),
                    if (name != null)
                      BullDetailsTableItem(
                        label: loc.recipientsFieldName,
                        displayValue: name,
                      ),
                    BullDetailsTableItem(
                      label: loc.recipientsCountry,
                      displayValue: recipient.jurisdiction.label(context),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const Gap(BullSpacing.md),
        BullButton.primary(
          label: loc.recipientsContinue,
          uppercase: true,
          onPressed: onUse,
        ),
        const Gap(BullSpacing.md),
      ],
    );
  }
}

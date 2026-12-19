import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullSectionHeader,
        BullSpacing,
        BullText,
        BullThemeX,
        BullTypographyX,
        Gap;

class FundExchangeScamWarningCard extends StatelessWidget {
  const FundExchangeScamWarningCard({super.key});

  @override
  Widget build(BuildContext context) {
    // Prototype `ex-scam`: the common tactics as a plain list.
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: BullSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BullSectionHeader(title: context.loc.fundExchangeWarningTacticsTitle),
          const Gap(8.0),
          ..._scammerTacticsStrings(context).map(
            (item) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('• ', style: context.bullType.body),
                  Expanded(
                    child: BullText(
                      item,
                      style: context.bullType.body,
                      color: context.bull.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<String> _scammerTacticsStrings(BuildContext context) => [
    context.loc.fundExchangeWarningTactic1,
    context.loc.fundExchangeWarningTactic2,
    context.loc.fundExchangeWarningTactic3,
    context.loc.fundExchangeWarningTactic4,
    context.loc.fundExchangeWarningTactic5,
    context.loc.fundExchangeWarningTactic6,
    context.loc.fundExchangeWarningTactic7,
    context.loc.fundExchangeWarningTactic8,
  ];
}

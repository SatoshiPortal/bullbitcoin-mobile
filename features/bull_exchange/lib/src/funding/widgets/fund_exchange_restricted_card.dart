import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_ui/bull_ui.dart' show BullNotice, BullNoticeTone;
import 'package:material_ui/material_ui.dart';

class FundExchangeRestrictedCard extends StatelessWidget {
  const FundExchangeRestrictedCard({super.key});

  @override
  Widget build(BuildContext context) {
    return BullNotice(
      title: context.loc.fundExchangeRestrictedTitle,
      body: context.loc.fundExchangeRestrictedMessage,
      tone: BullNoticeTone.error,
    );
  }
}

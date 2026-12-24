import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeDefaultWalletsPage;
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:exchange/exchange.dart';
import 'package:bull_exchange/src/default_wallets/default_wallets_editor.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'default_wallets_payout_fields.dart';

class DefaultWalletsView extends StatelessWidget {
  final Exchange exchange;
  final DefaultWalletsPayoutFields payoutFields;

  const DefaultWalletsView({
    required this.exchange,
    required this.payoutFields,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return ExchangeDefaultWalletsPage(
      title: context.loc.exchangeBitcoinWalletsTitle,
      onBack: () => context.pop(),
      editor: DefaultWalletsEditor(
        exchange: exchange,
        payoutFields: payoutFields,
      ),
    );
  }
}

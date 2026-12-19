import 'package:exchange/exchange.dart' show BtcNetwork;
import 'package:flutter/widgets.dart';

import 'exchange_l10n.dart';

/// The name of a payout network, as shown wherever bitcoin is sent to one.
String exchangeNetworkName(BuildContext context, BtcNetwork network) =>
    switch (network) {
      BtcNetwork.bitcoin => context.loc.dcaConfirmNetworkBitcoin,
      BtcNetwork.lightning => context.loc.dcaConfirmNetworkLightning,
      BtcNetwork.liquid => context.loc.dcaConfirmNetworkLiquid,
    };

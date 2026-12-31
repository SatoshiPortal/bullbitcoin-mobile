import 'package:exchange/exchange.dart' show BtcNetwork;
import 'package:flutter/widgets.dart';

import 'package:sync/sync.dart' show WalletKey;

/// `walletCards` lists the user's wallets, only those of its `rail` when given.
typedef ExchangePayinUi = ({
  /// The app's wallets as cards. A wallet whose balance cannot cover the
  /// sats given (fee aside) is shown but cannot be picked.
  Widget Function(
    BuildContext,
    ValueChanged<({WalletKey key, String? label, bool isDefault})>?,
    int amountSats, {
    BtcNetwork? rail,
  })
  walletCards,
  void Function(BuildContext) openWalletHome,
});

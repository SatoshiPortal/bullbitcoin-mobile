import 'package:bitcoin_price/bitcoin_price.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart' show BullAmountScope;

/// Supplies a wallet card's optional fiat slot without linking the shared
/// page to the price feature. The callback reads the amount scope where the
/// quote is rendered, not where the card's display data was mapped.
WalletCardFiatBuilder walletCardFiat(int balanceSat) =>
    (context, style, color) => FiatAmountText.quote(
      balanceSat,
      hideAmounts:
          BullAmountScope.maybeOf(context)?.snapshot.hideAmounts ?? true,
      style: style,
      color: color,
    );

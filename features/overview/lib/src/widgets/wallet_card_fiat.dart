import 'package:bitcoin_price/bitcoin_price.dart';
import 'package:bull_ui/bull_ui.dart' show BullAmountScope;
import 'package:overview_pages/overview_pages.dart' show WalletCardFiatBuilder;

/// Reads the amount scope where the quote is rendered, so hiding amounts
/// masks the fiat line together with the sats.
WalletCardFiatBuilder walletCardFiat(int balanceSat) =>
    (context, style) => FiatAmountText.quote(
      balanceSat,
      hideAmounts:
          BullAmountScope.maybeOf(context)?.snapshot.hideAmounts ?? true,
      style: style,
      color: style.color,
      amountOnly: true,
    );

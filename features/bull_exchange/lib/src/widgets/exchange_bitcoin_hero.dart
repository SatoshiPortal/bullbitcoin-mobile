import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/payin/views/exchange_order_result.dart';
import 'package:bull_ui/bull_ui.dart' show BullAmountHero;
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

/// The bitcoin an order gets, as the hero of its review (prototype
/// `ex-buy-review`): tapping the unit shows it in sats or BTC, for this
/// screen only.
class ExchangeBitcoinHero extends StatefulWidget {
  const ExchangeBitcoinHero({
    super.key,
    required this.btc,
    required this.unit,
    this.fiat,
  });

  final double btc;

  /// The user's unit, shown first.
  final BitcoinUnit unit;

  /// The line under the amount, such as `for $34.00`.
  final String? fiat;

  @override
  State<ExchangeBitcoinHero> createState() => _ExchangeBitcoinHeroState();
}

class _ExchangeBitcoinHeroState extends State<ExchangeBitcoinHero> {
  BitcoinUnit? _shown;

  @override
  Widget build(BuildContext context) {
    final unit = _shown ?? widget.unit;
    final other = unit == BitcoinUnit.sats ? BitcoinUnit.btc : BitcoinUnit.sats;
    return BullAmountHero(
      amount: exchangeDetailsBitcoin(context, widget.btc, unit: unit),
      unit: unit.code.toUpperCase(),
      fiat: widget.fiat,
      unitTooltip: context.loc.exchangeShowAmountIn(other.code),
      onUnitTap: () => setState(() => _shown = other),
    );
  }
}

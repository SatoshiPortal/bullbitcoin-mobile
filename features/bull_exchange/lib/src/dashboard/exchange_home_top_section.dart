import 'package:bull_exchange/src/exchange_balance_display.dart';
import 'package:exchange/exchange.dart' show UserBalance;
import 'package:exchange_pages/exchange_pages.dart' show ExchangeDashboardTop;
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

class ExchangeHomeTopSection extends StatelessWidget {
  const ExchangeHomeTopSection({
    required this.actions,
    required this.balances,
    required this.currency,
    super.key,
  });

  /// The most currencies listed under the main balance before "+N".
  static const int _maxOthers = 3;

  /// The shortcuts card, straddling the bottom edge of the dark area.
  final Widget actions;
  final List<UserBalance> balances;

  /// The account's own currency, shown as the main balance when held.
  final String? currency;

  @override
  Widget build(BuildContext context) {
    final hidden = context.exchangeBalancesHidden;
    final main =
        balances.where((b) => b.currencyCode == currency).firstOrNull ??
        balances.firstOrNull;
    final others = [
      for (final balance in balances)
        if (!identical(balance, main)) balance,
    ];
    final whole = NumberFormat('#,##0');
    return ExchangeDashboardTop(
      amount: main?.amount ?? 0,
      currencyCode: main?.currencyCode ?? currency ?? '',
      hideAmounts: hidden,
      others: [
        for (final other in others.take(_maxOthers))
          hidden
              ? other.currencyCode
              : '${other.currencyCode} ${whole.format(other.amount)}',
        if (others.length > _maxOthers) '+${others.length - _maxOthers}',
      ],
      actions: actions,
    );
  }
}

import 'package:bull_exchange/src/exchange_balance_display.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullPickerItem, showBullPickerItemsSheet;
import 'package:exchange/exchange.dart' show UserBalance;
import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeDashboardTop, ExchangeLocalizations;
import 'package:material_ui/material_ui.dart';

class ExchangeHomeTopSection extends StatefulWidget {
  const ExchangeHomeTopSection({
    required this.actions,
    required this.balances,
    required this.currency,
    super.key,
  });

  /// The shortcuts card, straddling the bottom edge of the dark area.
  final Widget actions;
  final List<UserBalance> balances;

  /// The account's own currency, shown as the main balance when held, until
  /// another one is tapped.
  final String? currency;

  @override
  State<ExchangeHomeTopSection> createState() => _ExchangeHomeTopSectionState();
}

class _ExchangeHomeTopSectionState extends State<ExchangeHomeTopSection> {
  /// The most currencies listed under the main balance before "+N".
  static const int _maxOthers = 3;

  /// The currencies in shown order, the main balance first. Display only: the
  /// account's own currency stays as it is, and leads again when the screen
  /// is reopened.
  List<String> _order = const [];

  @override
  void initState() {
    super.initState();
    _order = _defaultOrder();
  }

  @override
  void didUpdateWidget(ExchangeHomeTopSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final held = {for (final b in widget.balances) b.currencyCode};
    // A choice ends with its balance, so it cannot come back without a tap.
    if (oldWidget.currency != widget.currency ||
        !held.contains(_order.firstOrNull)) {
      _order = _defaultOrder();
      return;
    }
    _order = [
      ..._order.where(held.contains),
      ...held.where((code) => !_order.contains(code)),
    ];
  }

  /// The account's own currency first when held, then the account's order.
  List<String> _defaultOrder() {
    final held = {for (final b in widget.balances) b.currencyCode};
    final own = widget.currency;
    return [if (held.contains(own)) ?own, ...held.where((code) => code != own)];
  }

  void _makeMain(String currency) {
    final at = _order.indexOf(currency);
    if (at < 1) return;
    final main = _order.first;
    setState(() {
      _order = at > _maxOthers
          // Picked from "+N": the old main stays in view, next in line.
          ? [currency, ..._order.where((code) => code != currency)]
          // Tapped in the row: the two trade places.
          : [
              currency,
              ..._order.sublist(1, at),
              main,
              ..._order.sublist(at + 1),
            ];
    });
  }

  Future<void> _pickFromAll(List<UserBalance> balances) async {
    final loc = ExchangeLocalizations.of(context);
    final index = await showBullPickerItemsSheet<String>(
      context: context,
      title: loc.exchangeHomeBalanceLabel,
      value: balances.firstOrNull?.currencyCode,
      items: [
        for (final balance in balances)
          BullPickerItem(
            value: balance.currencyCode,
            label: loc.exchangeBalanceOf(balance.currencyCode),
            subtitle: context.formatExchangeBalance(
              balance.amount,
              balance.currencyCode,
            ),
          ),
      ],
    );
    if (index == null || !mounted) return;
    _makeMain(balances[index].currencyCode);
  }

  @override
  Widget build(BuildContext context) {
    final byCode = {
      for (final b in widget.balances.reversed) b.currencyCode: b,
    };
    final shown = [for (final code in _order) ?byCode[code]];
    final main = shown.firstOrNull;
    final others = shown.skip(1);
    return ExchangeDashboardTop(
      amount: main?.amount ?? 0,
      currencyCode: main?.currencyCode ?? widget.currency ?? '',
      hideAmounts: context.exchangeBalancesHidden,
      others: [
        for (final other in others.take(_maxOthers))
          (currencyCode: other.currencyCode, amount: other.amount),
      ],
      moreCount: others.skip(_maxOthers).length,
      onBalance: _makeMain,
      onMore: () => _pickFromAll(shown),
      actions: widget.actions,
    );
  }
}

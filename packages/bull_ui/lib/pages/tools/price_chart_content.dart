import 'dart:math' as math;

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/src/inputs/picker_choice.dart';
import 'package:material_ui/material_ui.dart';

part 'price_chart.dart';

/// The price above its history plot, laid out for a home's header: the
/// caller sizes it and paints the backdrop behind it.
class PriceChartContent extends StatelessWidget {
  const PriceChartContent({
    super.key,
    required this.points,
    required this.selectedIndex,
    required this.semanticLabel,
    required this.currency,
    required this.currencyFlag,
    required this.currencyLabel,
    required this.currencies,
    required this.foreground,
    required this.selection,
    required this.onSelect,
    required this.onCurrencyChanged,
  });

  final List<({double price, String label, String date})> points;
  final int? selectedIndex;
  final String semanticLabel;
  final String currency;
  final String currencyFlag;
  final String currencyLabel;
  final List<PickerChoice<String>> currencies;
  final Color foreground;
  final Color selection;
  final ValueChanged<int> onSelect;
  final ValueChanged<String> onCurrencyChanged;

  @override
  Widget build(BuildContext context) {
    final selectedIndex = this.selectedIndex;
    if (points.isEmpty) return const SizedBox.shrink();
    final displayed = selectedIndex != null && selectedIndex < points.length
        ? points[selectedIndex]
        : points.last;
    return Padding(
      padding: const EdgeInsets.only(bottom: 40),
      child: Stack(
        children: [
          Column(
            children: [
              const Gap(72),
              _PriceDisplay(
                price: displayed.label,
                date: displayed.date,
                currency: currency,
                currencyFlag: currencyFlag,
                currencyLabel: currencyLabel,
                currencies: pickerItemsOf(currencies),
                onCurrencyChanged: onCurrencyChanged,
                foregroundColor: foreground,
              ),
              const Gap(16),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 16),
                  child: _Chart(
                    prices: [for (final point in points) point.price],
                    dates: [for (final point in points) point.date],
                    semanticLabel: semanticLabel,
                    foregroundColor: foreground,
                    selectionColor: selection,
                    selectedIndex: selectedIndex,
                    onTap: onSelect,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

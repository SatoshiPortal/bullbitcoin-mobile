import 'dart:math' as math;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

part 'price_chart.dart';

class PriceHistoryPage extends StatelessWidget {
  const PriceHistoryPage({
    super.key,
    required this.title,
    required this.onBack,
    required this.chart,
  });

  final String title;
  final VoidCallback onBack;
  final Widget chart;

  /// Formats a fiat price with thousands separators and two decimals, matching
  /// the app's currency chart display without requiring `package:intl`.
  static String formatPrice(double price) {
    final negative = price < 0;
    final fixed = price.abs().toStringAsFixed(2);
    final parts = fixed.split('.');
    final whole = parts[0];
    final grouped = StringBuffer();
    for (var i = 0; i < whole.length; i++) {
      if (i > 0 && (whole.length - i) % 3 == 0) grouped.write(',');
      grouped.write(whole[i]);
    }
    return '${negative ? '-' : ''}$grouped.${parts[1]}';
  }

  static Widget chartContent({
    required List<({double price, String label, String date})> points,
    required int? selectedIndex,
    required String semanticLabel,
    required String currency,
    required String currencyFlag,
    required String currencyLabel,
    required List<BullPickerItem<String>> currencies,
    required Color foreground,
    required Color selection,
    required ValueChanged<int> onSelect,
    required ValueChanged<String> onCurrencyChanged,
  }) {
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
                currencies: currencies,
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

  @override
  Widget build(BuildContext context) => BullScaffold(
    body: SafeArea(
      child: Column(
        children: [
          BullTopBar(title: title, onBack: onBack),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                child: Container(
                  color: Theme.of(context).brightness == .dark
                      ? context.bull.background
                      : context.bull.surface,
                  height: constraints.maxHeight < 320
                      ? 320
                      : constraints.maxHeight,
                  child: chart,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

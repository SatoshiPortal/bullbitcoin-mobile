import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show StatefulBuilder;

class ToolsPriceHistoryFrame extends StatefulWidget {
  const ToolsPriceHistoryFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  State<ToolsPriceHistoryFrame> createState() => _ToolsPriceHistoryFrameState();
}

class _ToolsPriceHistoryFrameState extends State<ToolsPriceHistoryFrame> {
  static const _dates = [
    'Dec 1, 2026, 12:00 PM',
    'Dec 2, 2026, 12:00 PM',
    'Dec 3, 2026, 12:00 PM',
    'Dec 4, 2026, 12:00 PM',
    'Dec 5, 2026, 12:00 PM',
  ];
  static const _cad = [126510.0, 125000.0, 128300.0, 126700.0, 130500.0];
  static const _usd = [90320.0, 89286.0, 91643.0, 90500.0, 93214.0];

  var _currency = 'CAD';
  int? _selected;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (context) => StatefulBuilder(
      builder: (context, setPageState) {
        final prices = _currency == 'CAD' ? _cad : _usd;
        return PriceHistoryPage(
          title: 'Price history',
          onBack: () => AtlasLink.back(context),
          chart: PriceHistoryPage.chartContent(
            points: [
              for (var index = 0; index < prices.length; index++)
                (
                  price: prices[index],
                  label: PriceHistoryPage.formatPrice(prices[index]),
                  date: _dates[index],
                ),
            ],
            selectedIndex: _selected,
            semanticLabel: 'Price history',
            currency: _currency,
            currencyFlag: _currency == 'CAD' ? '🇨🇦' : '🇺🇸',
            currencyLabel: 'Fiat currency',
            currencies: const [
              BullPickerItem(value: 'CAD', label: '🇨🇦 CAD'),
              BullPickerItem(value: 'USD', label: '🇺🇸 USD'),
            ],
            foreground: context.bull.text,
            selection: context.bull.text,
            onSelect: (value) => setPageState(() => _selected = value),
            onCurrencyChanged: (value) => setPageState(() {
              _currency = value;
              _selected = null;
            }),
          ),
        );
      },
    ),
  );
}

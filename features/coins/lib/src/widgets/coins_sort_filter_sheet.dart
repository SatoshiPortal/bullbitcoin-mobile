import 'package:bull_ui/bull_ui.dart';
import 'package:coins/src/domain/utxo_sort_filter.dart';
import 'package:coins_pages/coins_pages.dart';

/// Resolves the coin filter model and its labels for the shared sheet.
class CoinsSortFilterSheet extends StatelessWidget {
  const CoinsSortFilterSheet({
    super.key,
    required this.filter,
    required this.allLabels,
    required this.onApply,
    required this.onReset,
    this.showKeychain = true,
  });

  final CoinsFilter filter;
  final Set<String> allLabels;
  final ValueChanged<CoinsFilter> onApply;
  final VoidCallback onReset;
  final bool showKeychain;

  static const _frozenOrder = [
    FrozenFilter.all,
    FrozenFilter.unfrozen,
    FrozenFilter.frozen,
  ];

  @override
  Widget build(BuildContext context) {
    return CoinsSortFilterPanel(
      selection: (
        sort: filter.sort.index,
        keychain: filter.keychain.index,
        frozen: _frozenOrder.indexOf(filter.frozen),
        labels: filter.labels,
      ),
      allLabels: allLabels,
      showKeychain: showKeychain,
      onApply: (choice) => onApply(
        CoinsFilter(
          sort: CoinsSort.values[choice.sort],
          keychain: KeychainFilter.values[choice.keychain],
          frozen: _frozenOrder[choice.frozen],
          labels: choice.labels,
        ),
      ),
      onReset: onReset,
    );
  }
}

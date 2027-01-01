import 'package:coins_pages/coins_pages.dart' show CoinSelectionContent;
import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart';

typedef CoinSelectionEntry = ({
  Outpoint outpoint,
  Sats amount,
  String address,
  String addressType,
});

typedef CoinSelectionLabels = ({
  String title,
  String close,
  String Function(String amount) requested,
  String insufficient,
  String address,
  String type,
  String done,
});

/// The caller supplies currently eligible coins and owns the address renderer.
/// This sheet never authorizes spending; the spend path checks eligibility again.
class CoinSelectionSheet extends StatefulWidget {
  final BitcoinUnit bitcoinUnit;
  final double? exchangeRate;
  final String fiatCurrency;
  final List<CoinSelectionEntry> coins;
  final Set<Outpoint> initialSelection;
  final Sats requestedAmount;
  final CoinSelectionLabels labels;
  final ValueChanged<Set<Outpoint>> onDone;
  final ValueChanged<Outpoint>? onToggle;
  final bool? doneEnabled;
  final bool? showInsufficient;
  final Widget? Function(CoinSelectionEntry)? statusBuilder;
  final Widget? Function(CoinSelectionEntry)? labelsBuilder;
  final bool Function(CoinSelectionEntry)? showAddressType;

  /// Renders the displayed address, including any accessible actions it offers.
  final Widget Function(String address, TextStyle style, Color color)
  addressBuilder;

  const CoinSelectionSheet({
    super.key,
    required this.bitcoinUnit,
    required this.exchangeRate,
    required this.fiatCurrency,
    required this.coins,
    required this.initialSelection,
    required this.requestedAmount,
    required this.labels,
    required this.onDone,
    required this.addressBuilder,
    this.onToggle,
    this.doneEnabled,
    this.showInsufficient,
    this.statusBuilder,
    this.labelsBuilder,
    this.showAddressType,
  });

  @override
  State<CoinSelectionSheet> createState() => _CoinSelectionSheetState();
}

class _CoinSelectionSheetState extends State<CoinSelectionSheet> {
  late Set<Outpoint> _selected;

  @override
  void initState() {
    super.initState();
    _selected = {
      for (final coin in widget.coins)
        if (widget.initialSelection.contains(coin.outpoint)) coin.outpoint,
    };
  }

  @override
  void didUpdateWidget(CoinSelectionSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    final eligible = {for (final coin in widget.coins) coin.outpoint};
    _selected.removeWhere((outpoint) => !eligible.contains(outpoint));
  }

  void _toggle(Outpoint outpoint) {
    final onToggle = widget.onToggle;
    if (onToggle != null) {
      onToggle(outpoint);
      return;
    }
    setState(() {
      if (!_selected.remove(outpoint)) _selected.add(outpoint);
    });
  }

  String _formatBitcoin(BigInt amount) => switch (widget.bitcoinUnit) {
    BitcoinUnit.btc => FormatAmount.btc(
      ConvertAmount.satsToBtc(amount.toInt()),
    ),
    BitcoinUnit.sats => FormatAmount.sats(amount.toInt()),
  };

  String? _formatFiat(BigInt amount) {
    final rate = widget.exchangeRate;
    if (rate == null || rate <= 0) return null;
    return FormatAmount.fiat(
      ConvertAmount.satsToFiat(amount.toInt(), rate),
      widget.fiatCurrency,
    );
  }

  @override
  Widget build(BuildContext context) {
    final labels = widget.labels;
    final preferences = BullAmountScope.maybeOf(context)?.snapshot;
    final hidden =
        preferences == null || !preferences.isReady || preferences.hideAmounts;
    final selected = widget.onToggle == null
        ? _selected
        : widget.initialSelection;
    final coins = {for (final coin in widget.coins) coin.outpoint: coin}.values
        .toList();
    final total = coins
        .where((coin) => selected.contains(coin.outpoint))
        .fold(BigInt.zero, (sum, coin) => sum + coin.amount.value);
    final hasEnough = total >= widget.requestedAmount.value;

    return CoinSelectionContent(
      total: hidden ? null : (sats: total.toInt(), unit: widget.bitcoinUnit),
      totalFiat: hidden ? null : _formatFiat(total),
      coins: [
        for (final coin in coins)
          (
            id: coin.outpoint,
            amount: hidden
                ? null
                : (sats: coin.amount.value.toInt(), unit: widget.bitcoinUnit),
            fiat: hidden ? null : _formatFiat(coin.amount.value),
            address: coin.address,
            addressType: (widget.showAddressType?.call(coin) ?? true)
                ? coin.addressType
                : null,
            selected: selected.contains(coin.outpoint),
            status: widget.statusBuilder?.call(coin),
            labels: widget.labelsBuilder?.call(coin),
            onToggle: () => _toggle(coin.outpoint),
          ),
      ],
      copy: (
        title: labels.title,
        close: labels.close,
        requested: labels.requested(
          hidden
              ? CoinSelectionContent.hiddenAmount
              : _formatBitcoin(widget.requestedAmount.value),
        ),
        insufficient: labels.insufficient,
        address: labels.address,
        type: labels.type,
        done: labels.done,
      ),
      showInsufficient: widget.showInsufficient ?? !hasEnough,
      addressBuilder: widget.addressBuilder,
      onClose: () => Navigator.of(context).pop(),
      onDone: (widget.doneEnabled ?? hasEnough)
          ? () {
              final navigator = Navigator.of(context);
              widget.onDone(Set.unmodifiable(selected));
              if (navigator.mounted) navigator.pop();
            }
          : null,
    );
  }
}

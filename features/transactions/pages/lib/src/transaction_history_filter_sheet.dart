import '../generated/l10n/transactions_localizations.dart';

import 'package:bull_ui/bull_ui.dart';

/// The activity filter options, named by what they filter rather than by their
/// translated label: the sheet owns the wording in every locale.
enum TransactionHistoryFilterKind {
  all,
  send,
  receive,
  transfer,
  payjoin,
  sell,
  buy,
  withdraw,
  pay,
  funding,
  reward,
  refund;

  String label(BuildContext context) {
    final loc = TransactionsLocalizations.of(context);
    return switch (this) {
      all => loc.transactionFilterAll,
      send => loc.transactionFilterSend,
      receive => loc.transactionFilterReceive,
      transfer => loc.transactionFilterTransfer,
      payjoin => loc.transactionFilterPayjoin,
      sell => loc.transactionFilterSell,
      buy => loc.transactionFilterBuy,
      withdraw => loc.transactionFilterWithdraw,
      pay => loc.transactionFilterPay,
      funding => loc.transactionFilterFunding,
      reward => loc.transactionFilterReward,
      refund => loc.transactionFilterRefund,
    };
  }
}

/// Multi-select activity filters that apply immediately on tap.
///
/// An empty selection (or one containing [all]) represents "All" active.
class TransactionHistoryFilterSheet<T extends Object> extends StatefulWidget {
  final Set<T> selected;
  final T all;
  final Map<T, TransactionHistoryFilterKind> walletTypes;
  final Map<T, TransactionHistoryFilterKind> orderTypes;
  final ValueChanged<Set<T>> onChanged;

  const TransactionHistoryFilterSheet._({
    required this.selected,
    required this.all,
    required this.walletTypes,
    required this.orderTypes,
    required this.onChanged,
  });

  static Future<void> show<T extends Object>({
    required BuildContext context,
    required Set<T> selected,
    required T all,
    required Map<T, TransactionHistoryFilterKind> walletTypes,
    required Map<T, TransactionHistoryFilterKind> orderTypes,
    required ValueChanged<Set<T>> onChanged,
  }) => BullBottomSheet.show<void>(
    context: context,
    child: TransactionHistoryFilterSheet<T>._(
      selected: selected,
      all: all,
      walletTypes: walletTypes,
      orderTypes: orderTypes,
      onChanged: onChanged,
    ),
  );

  @override
  State<TransactionHistoryFilterSheet<T>> createState() =>
      _TransactionHistoryFilterSheetState<T>();
}

class _TransactionHistoryFilterSheetState<T extends Object>
    extends State<TransactionHistoryFilterSheet<T>> {
  late Set<T> _selected = _normalize(widget.selected);

  bool get _isAll => _selected.isEmpty;

  Set<T> _normalize(Set<T> values) {
    if (values.contains(widget.all)) return <T>{};
    final available = <T>{...widget.walletTypes.keys, ...widget.orderTypes.keys}
      ..remove(widget.all);
    return values.where(available.contains).toSet();
  }

  bool _isSelected(T value) =>
      value == widget.all ? _isAll : _selected.contains(value);

  void _toggle(T value) {
    final Set<T> next;
    if (value == widget.all) {
      if (_selected.isEmpty) return;
      next = <T>{};
    } else {
      next = Set<T>.of(_selected);
      if (!next.add(value)) {
        next.remove(value);
      }
    }
    setState(() => _selected = next);
    widget.onChanged(Set<T>.unmodifiable(next));
  }

  void _reset() {
    if (_selected.isEmpty) return;
    setState(() => _selected = <T>{});
    widget.onChanged(const {});
  }

  @override
  Widget build(BuildContext context) {
    final loc = TransactionsLocalizations.of(context);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          BullSpacing.md,
          BullSpacing.sm,
          BullSpacing.md,
          BullSpacing.md,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              namesRoute: true,
              child: Text(
                loc.activityFilters,
                style: context.bullType.sheetTitle,
              ),
            ),
            if (widget.walletTypes.isNotEmpty) ...[
              BullSectionHeader(title: loc.activityWallet),
              _segmentedOptions(context, widget.walletTypes),
            ],
            if (widget.orderTypes.isNotEmpty) ...[
              BullSectionHeader(title: loc.activityOrders),
              _segmentedOptions(context, widget.orderTypes),
            ],
            const Gap(BullSpacing.md),
            BullButton.secondary(
              label: loc.activityReset,
              onPressed: _isAll ? null : _reset,
              height: BullSizes.touchTarget,
              wrapLabel: true,
            ),
          ],
        ),
      ),
    );
  }

  Widget _segmentedOptions(
    BuildContext context,
    Map<T, TransactionHistoryFilterKind> map,
  ) {
    final labelStyle = context.bullType.caption.copyWith(
      fontWeight: FontWeight.w500,
    );
    final options = map.entries.toList(growable: false);

    Widget track(int start, int end) => BullMultiSegmented(
      items: {for (var i = start; i < end; i++) '$i'},
      selectedValues: {
        for (var i = start; i < end; i++)
          if (_isSelected(options[i].key)) '$i',
      },
      onToggled: (id) => _toggle(options[int.parse(id)].key),
      labelBuilder: (id) => options[int.parse(id)].value.label(context),
      labelStyle: labelStyle,
      height: BullSizes.touchTarget,
      fitLabels: true,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxPerRow = constraints.maxWidth >= 360 ? 4 : 3;
        if (options.length <= maxPerRow) {
          return track(0, options.length);
        }
        final rowCount = (options.length + maxPerRow - 1) ~/ maxPerRow;
        final baseSize = options.length ~/ rowCount;
        final remainder = options.length % rowCount;
        final rows = <Widget>[];
        var offset = 0;
        for (var row = 0; row < rowCount; row++) {
          final size = baseSize + (row < remainder ? 1 : 0);
          if (row > 0) rows.add(const Gap(BullSpacing.xxs));
          rows.add(track(offset, offset + size));
          offset += size;
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: rows,
        );
      },
    );
  }
}

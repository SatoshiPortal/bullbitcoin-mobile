import 'package:bull_ui/bull_ui.dart';

typedef TransactionHistoryFilterCopy = ({
  String title,
  String walletActivity,
  String exchangeOrders,
  String reset,
  String apply,
});

/// A draft of one exclusive activity type. Only Apply returns a selection.
class TransactionHistoryFilterSheet<T extends Object> extends StatefulWidget {
  final T selection;
  final T all;
  final Map<T, String> walletTypes;
  final Map<T, String> orderTypes;
  final TransactionHistoryFilterCopy copy;

  const TransactionHistoryFilterSheet._({
    required this.selection,
    required this.all,
    required this.walletTypes,
    required this.orderTypes,
    required this.copy,
  });

  static Future<T?> show<T extends Object>({
    required BuildContext context,
    required T selection,
    required T all,
    required Map<T, String> walletTypes,
    required Map<T, String> orderTypes,
    required TransactionHistoryFilterCopy copy,
  }) => BullBottomSheet.show<T>(
    context: context,
    child: TransactionHistoryFilterSheet<T>._(
      selection: selection,
      all: all,
      walletTypes: walletTypes,
      orderTypes: orderTypes,
      copy: copy,
    ),
  );

  @override
  State<TransactionHistoryFilterSheet<T>> createState() =>
      _TransactionHistoryFilterSheetState<T>();
}

class _TransactionHistoryFilterSheetState<T extends Object>
    extends State<TransactionHistoryFilterSheet<T>> {
  late T _draft = widget.selection;

  void _select(T value) => setState(() => _draft = value);

  @override
  Widget build(BuildContext context) {
    final copy = widget.copy;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              namesRoute: true,
              child: Text(copy.title, style: context.bullType.sheetTitle),
            ),
            if (widget.walletTypes.isNotEmpty) ...[
              BullSectionHeader(title: copy.walletActivity),
              _walletOptions(context),
            ],
            BullSectionHeader(title: copy.exchangeOrders),
            for (final option in widget.orderTypes.entries) _picker(option),
            const Gap(16),
            Row(
              children: [
                Expanded(
                  child: BullButton.secondary(
                    label: copy.reset,
                    onPressed: () => _select(widget.all),
                    height: 48,
                    wrapLabel: true,
                  ),
                ),
                const Gap(12),
                Expanded(
                  child: BullButton.primary(
                    label: copy.apply,
                    onPressed: () => Navigator.pop(context, _draft),
                    height: 48,
                    wrapLabel: true,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _picker(MapEntry<T, String> option) => BullPickerRow(
    label: option.value,
    selected: _draft == option.key,
    onPressed: () => _select(option.key),
  );

  Widget _walletOptions(BuildContext context) {
    final labelStyle = context.bullType.caption.copyWith(fontWeight: .w500);
    final options = widget.walletTypes.entries.toList(growable: false);
    final selected = options.indexWhere((entry) => entry.key == _draft);
    Widget track(int start, int end) => BullSegmented(
      items: {for (var i = start; i < end; i++) '$i'},
      initialValue: selected >= start && selected < end ? '$selected' : null,
      onSelected: (id) => _select(options[int.parse(id)].key),
      labelBuilder: (id) => options[int.parse(id)].value,
      labelStyle: labelStyle,
      controlled: true,
      allowEmptySelection: true,
      height: 48,
      fitLabels: true,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 400 || options.length <= 3) {
          return track(0, options.length);
        }
        final split = (options.length + 1) ~/ 2;
        return Column(
          children: [
            track(0, split),
            const Gap(4),
            track(split, options.length),
          ],
        );
      },
    );
  }
}

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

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
    final theme = Theme.of(context);
    final type = context.bullType;
    final labelStyle = type.caption.copyWith(fontWeight: FontWeight.w500);
    final options = widget.walletTypes.entries.toList(growable: false);
    final selected = options.indexWhere((entry) => entry.key == _draft);
    return LayoutBuilder(
      builder: (context, constraints) {
        // Match the kit's track inset and segment padding; fall back before
        // an option would break inside a translated word.
        final width = (constraints.maxWidth - 8) / options.length - 24;
        final painter = TextPainter(
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        );
        final fits = options.every((option) {
          painter.text = TextSpan(
            text: option.value,
            style: labelStyle.copyWith(fontWeight: FontWeight.w700),
          );
          painter.layout();
          return painter.width <= width;
        });
        painter.dispose();
        if (!fits) {
          return Column(
            children: [for (final option in options) _picker(option)],
          );
        }
        if (selected >= 0) {
          return Theme(
            data: theme.copyWith(
              extensions: [
                ...theme.extensions.values,
                type.copyWith(label: labelStyle),
              ],
            ),
            child: BullSegmented(
              items: {for (final i in options.asMap().keys) '$i'},
              initialValue: '$selected',
              labelBuilder: (id) => options[int.parse(id)].value,
              onSelected: (id) => _select(options[int.parse(id)].key),
              height: 48,
              fitLabels: true,
            ),
          );
        }
        // The kit requires a selected segment. An exchange order leaves the
        // wallet track neutral; don't mark All as selected as well.
        final colors = context.bull;
        final radius = BorderRadius.circular(context.bullShapes.button);
        return Material(
          color: theme.brightness == Brightness.dark
              ? colors.surfaceContainer
              : colors.textMuted.withValues(alpha: .1),
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Row(
              children: [
                for (final option in options)
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: false,
                      inMutuallyExclusiveGroup: true,
                      child: InkWell(
                        onTap: () => _select(option.key),
                        child: SizedBox(
                          height: 48,
                          child: Center(
                            child: Text(
                              option.value,
                              style: labelStyle.copyWith(
                                color: colors.secondary,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

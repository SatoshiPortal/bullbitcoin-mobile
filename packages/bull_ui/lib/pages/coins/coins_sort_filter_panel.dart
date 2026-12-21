import 'package:bull_ui/bull_ui.dart';

typedef CoinsSortFilterChoice = ({
  int sort,
  int keychain,
  int frozen,
  Set<String> labels,
});

typedef CoinsSortFilterCopy = ({
  String title,
  String sort,
  List<String> sorts,
  String keychain,
  List<String> keychains,
  String frozen,
  List<String> frozenStates,
  String labels,
  String reset,
  String apply,
});

/// Edits a draft of the resolved choices; the caller applies it on confirm.
class CoinsSortFilterPanel extends StatefulWidget {
  const CoinsSortFilterPanel({
    super.key,
    required this.copy,
    required this.selection,
    required this.allLabels,
    required this.onApply,
    required this.onReset,
    this.showKeychain = true,
  });

  final CoinsSortFilterCopy copy;
  final CoinsSortFilterChoice selection;
  final Set<String> allLabels;
  final ValueChanged<CoinsSortFilterChoice> onApply;
  final VoidCallback onReset;
  final bool showKeychain;

  @override
  State<CoinsSortFilterPanel> createState() => _CoinsSortFilterPanelState();

  static Future<void> show(BuildContext context, {required Widget child}) =>
      BullBottomSheet.show<void>(context: context, child: child);
}

class _CoinsSortFilterPanelState extends State<CoinsSortFilterPanel> {
  late int _sort = widget.selection.sort;
  late int _keychain = widget.selection.keychain;
  late int _frozen = widget.selection.frozen;
  late final Set<String> _labels = {...widget.selection.labels};

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final copy = widget.copy;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The sheet draws the grab handle.
          // Prototype `wa-coin-filter .h2`: the display face at 30.
          Semantics(
            header: true,
            child: Text(
              copy.title,
              style: context.bullType.sheetTitle.copyWith(color: colors.text),
            ),
          ),
          const SizedBox(height: 16),

          // Prototype `wa-coin-filter`: four short options in one segment.
          _sectionLabel(context, copy.sort),
          BullSegmented(
            outlined: true,
            items: copy.sorts.toSet(),
            initialValue: copy.sorts[_sort],
            onSelected: (value) =>
                setState(() => _sort = copy.sorts.indexOf(value)),
          ),
          const SizedBox(height: 20),

          if (widget.showKeychain) ...[
            _sectionLabel(context, copy.keychain),
            BullSegmented(
              outlined: true,
              items: copy.keychains.toSet(),
              initialValue: copy.keychains[_keychain],
              onSelected: (value) =>
                  setState(() => _keychain = copy.keychains.indexOf(value)),
            ),
            const SizedBox(height: 20),
          ],
          _sectionLabel(context, copy.frozen),
          BullSegmented(
            outlined: true,
            items: copy.frozenStates.toSet(),
            initialValue: copy.frozenStates[_frozen],
            onSelected: (value) =>
                setState(() => _frozen = copy.frozenStates.indexOf(value)),
          ),

          if (widget.allLabels.isNotEmpty) ...[
            const SizedBox(height: 20),
            _sectionLabel(context, copy.labels),
            Wrap(
              spacing: 8,
              runSpacing: 0,
              children: [
                for (final label in widget.allLabels)
                  Semantics(
                    button: true,
                    selected: _labels.contains(label),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() {
                        if (!_labels.remove(label)) _labels.add(label);
                      }),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minWidth: BullSizes.touchTarget,
                          minHeight: BullSizes.touchTarget,
                        ),
                        child: Center(
                          widthFactor: 1,
                          heightFactor: 1,
                          child: _toggleChip(
                            context,
                            label,
                            _labels.contains(label),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],

          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: BullButton.secondary(
                  label: copy.reset,
                  uppercase: true,
                  onPressed: () {
                    widget.onReset();
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: BullButton.primary(
                  label: copy.apply,
                  uppercase: true,
                  onPressed: () {
                    widget.onApply((
                      sort: _sort,
                      keychain: _keychain,
                      frozen: _frozen,
                      labels: _labels,
                    ));
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _sectionLabel(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text.toUpperCase(),
        // Prototype `.sec`.
        style: context.bullType.caption.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: 1.2,
          color: context.bull.textMuted,
        ),
      ),
    );
  }

  Widget _toggleChip(BuildContext context, String label, bool active) {
    final colors = context.bull;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: active ? colors.primary.withValues(alpha: 0.08) : colors.surface,
        borderRadius: BorderRadius.circular(context.bullShapes.button),
        border: Border.all(
          color: active ? colors.primary : colors.outlineVariant,
          width: active ? 1.5 : 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          BullIcon(
            BullIcons.sell,
            size: 12,
            color: active ? colors.primaryText : colors.textMuted,
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: context.bullType.caption.copyWith(
              fontWeight: FontWeight.w500,
              color: active ? colors.primaryText : colors.text,
            ),
          ),
        ],
      ),
    );
  }
}

import 'package:bull_ui/bull_ui.dart';

typedef CoinsSortFilterChoice = ({
  int sort,
  int keychain,
  int frozen,
  Set<String> labels,
});

typedef CoinsSortFilterCopy = ({
  String title,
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
          Center(
            child: Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: colors.outlineVariant,
                borderRadius: BorderRadius.circular(context.bullShapes.dot),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            copy.title,
            style: context.bullType.body.copyWith(
              fontWeight: FontWeight.w700,
              color: colors.text,
            ),
          ),
          const SizedBox(height: 16),

          _sortGrid(context),
          const SizedBox(height: 20),

          if (widget.showKeychain) ...[
            _sectionLabel(context, copy.keychain),
            BullSegmented(
              items: copy.keychains.toSet(),
              initialValue: copy.keychains[_keychain],
              onSelected: (value) =>
                  setState(() => _keychain = copy.keychains.indexOf(value)),
            ),
            const SizedBox(height: 20),
          ],
          _sectionLabel(context, copy.frozen),
          BullSegmented(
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
              runSpacing: 8,
              children: [
                for (final label in widget.allLabels)
                  GestureDetector(
                    onTap: () => setState(() {
                      if (!_labels.remove(label)) _labels.add(label);
                    }),
                    child: _toggleChip(context, label, _labels.contains(label)),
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
                  onPressed: () {
                    widget.onReset();
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: BullButton.primary(
                  label: copy.apply,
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
        style: context.bullType.caption.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: 0.3,
          color: context.bull.textMuted,
        ),
      ),
    );
  }

  Widget _sortGrid(BuildContext context) {
    final options = widget.copy.sorts;
    return Column(
      children: [
        for (var row = 0; row < 2; row++) ...[
          if (row > 0) const SizedBox(height: 8),
          Row(
            children: [
              for (var col = 0; col < 2; col++) ...[
                if (col > 0) const SizedBox(width: 8),
                Expanded(
                  child: _sortButton(
                    context,
                    row * 2 + col,
                    options[row * 2 + col],
                  ),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }

  Widget _sortButton(BuildContext context, int sort, String label) {
    final colors = context.bull;
    final active = _sort == sort;
    return GestureDetector(
      onTap: () => setState(() => _sort = sort),
      child: Container(
        height: 44,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: active
              ? colors.primary.withValues(alpha: 0.08)
              : colors.transparent,
          borderRadius: BorderRadius.circular(context.bullShapes.button),
          border: Border.all(
            color: active ? colors.primary : colors.outlineVariant,
            width: active ? 1.5 : 1,
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: context.bullType.caption.copyWith(
            color: active ? colors.primary : colors.text,
            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
          ),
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
            color: active ? colors.primary : colors.textMuted,
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: context.bullType.caption.copyWith(
              fontWeight: FontWeight.w500,
              color: active ? colors.primary : colors.text,
            ),
          ),
        ],
      ),
    );
  }
}

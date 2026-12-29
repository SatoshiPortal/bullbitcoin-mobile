import 'package:material_ui/material_ui.dart';

import '../buttons/bull_action_stack.dart';
import '../data_display/bull_label_chip.dart';
import '../inputs/bull_input_text.dart';
import '../inputs/bull_suggestion_chip.dart';
import '../layout/gap.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';
import '../theme/bull_typography.dart';
import 'bull_sheet_content.dart';

/// Stores or drops one label; resolves to whether the change was kept.
typedef BullLabelChange = Future<bool> Function(String label);

/// Shared sheet that shows, adds and removes the private labels of one thing
/// (a receive address, a coin, a transaction). Open with
/// [BullBottomSheet.show] (`avoidKeyboard: true`).
///
/// The caller stores each change: [onAdd] and [onRemove] resolve to whether
/// it was kept, and the sheet shows the result at once. Enter, or the field's
/// add action, adds what was typed; a chip under "Your labels" adds that
/// label; a label's remove control removes it.
final class BullLabelsSheet extends StatefulWidget {
  final String title;
  final String inputHint;
  final String addLabel;
  final String doneLabel;
  final String suggestionsTitle;
  final String Function(String label) removeTooltip;
  final List<String> labels;
  final Future<Set<String>>? suggestionsFuture;
  final String? Function(String value)? validator;
  final BullLabelChange onAdd;
  final BullLabelChange onRemove;

  const BullLabelsSheet({
    super.key,
    required this.title,
    required this.inputHint,
    required this.addLabel,
    required this.doneLabel,
    required this.suggestionsTitle,
    required this.removeTooltip,
    required this.labels,
    required this.onAdd,
    required this.onRemove,
    this.suggestionsFuture,
    this.validator,
  });

  @override
  State<BullLabelsSheet> createState() => _BullLabelsSheetState();
}

final class _BullLabelsSheetState extends State<BullLabelsSheet> {
  final _controller = TextEditingController();
  final _focus = FocusNode(debugLabel: 'bull labels');
  late final List<String> _labels = [...widget.labels];
  final Set<String> _busy = {};
  String? _error;

  String get _trimmed => _controller.text.trim();

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_onTextChanged);
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onTextChanged() => setState(() {
    _error = _trimmed.isEmpty ? null : widget.validator?.call(_controller.text);
  });

  bool _has(String label) =>
      _labels.any((each) => each.toLowerCase() == label.toLowerCase());

  Future<void> _add(String value) async {
    final label = value.trim();
    if (label.isEmpty || _busy.contains(label)) return;
    if (widget.validator?.call(label) != null) return;
    if (_has(label)) {
      _controller.clear();
      return;
    }
    setState(() => _busy.add(label));
    final kept = await widget.onAdd(label);
    if (!mounted) return;
    setState(() {
      _busy.remove(label);
      if (kept) {
        _labels.add(label);
        if (_trimmed == label) _controller.clear();
      }
    });
  }

  Future<void> _remove(String label) async {
    if (_busy.contains(label)) return;
    setState(() => _busy.add(label));
    final removed = await widget.onRemove(label);
    if (!mounted) return;
    setState(() {
      _busy.remove(label);
      if (removed) _labels.remove(label);
    });
  }

  void _done() {
    _focus.unfocus();
    Navigator.pop(context);
  }

  Widget _suggestions() {
    final future = widget.suggestionsFuture;
    if (future == null) return const SizedBox.shrink();
    return FutureBuilder<Set<String>>(
      future: future,
      builder: (context, snapshot) {
        final query = _trimmed.toLowerCase();
        final offered = (snapshot.data ?? const <String>{})
            .where((label) => !_has(label))
            .where((label) => label.toLowerCase().contains(query))
            .take(24)
            .toList();
        if (offered.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Gap(BullSpacing.md),
            Text(
              widget.suggestionsTitle,
              style: context.bullType.label.copyWith(
                color: context.bull.textMuted,
              ),
            ),
            const Gap(BullSpacing.xs),
            Wrap(
              spacing: BullSpacing.xs,
              runSpacing: BullSpacing.xs,
              children: [
                for (final label in offered)
                  BullSuggestionChip(
                    label: label,
                    onPressed: () => _add(label),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final canAdd = _trimmed.isNotEmpty && _error == null;
    return BullSheetContent(
      title: widget.title,
      close: BullSheetCloseAction(
        tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
        onPressed: _done,
      ),
      body: Padding(
        padding: const EdgeInsets.symmetric(vertical: BullSpacing.sm),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullInputText(
              controller: _controller,
              focusNode: _focus,
              value: _controller.text,
              onChanged: (_) {},
              semanticLabel: widget.inputHint,
              hint: widget.inputHint,
              maxLines: 1,
              onDone: (value) {
                _add(value);
                _focus.requestFocus();
              },
              rightIcon: canAdd
                  ? Text(
                      widget.addLabel,
                      style: context.bullType.label.copyWith(
                        fontWeight: FontWeight.w600,
                        color: colors.primaryText,
                      ),
                    )
                  : null,
              onRightTap: canAdd ? () => _add(_controller.text) : null,
              rightActionLabel: canAdd ? widget.addLabel : null,
              decorateRightAction: false,
            ),
            if (_error case final error?) ...[
              const Gap(BullSpacing.xxs),
              Text(
                error,
                style: context.bullType.label.copyWith(
                  fontWeight: FontWeight.w400,
                  color: colors.error,
                ),
              ),
            ],
            if (_labels.isNotEmpty) ...[
              const Gap(BullSpacing.sm),
              Wrap(
                spacing: BullSpacing.xs,
                runSpacing: BullSpacing.xs,
                children: [
                  for (final label in _labels)
                    BullLabelChip(
                      label: label,
                      onRemove: () => _remove(label),
                      removeTooltip: widget.removeTooltip(label),
                      isRemoving: _busy.contains(label),
                    ),
                ],
              ),
            ],
            _suggestions(),
          ],
        ),
      ),
      footer: BullActionStack(
        primary: BullStackAction(label: widget.doneLabel, onPressed: _done),
      ),
    );
  }
}

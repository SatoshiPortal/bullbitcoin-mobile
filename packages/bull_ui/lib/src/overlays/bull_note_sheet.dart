import 'package:material_ui/material_ui.dart';

import '../buttons/bull_action_stack.dart';
import '../inputs/bull_input_text.dart';
import '../inputs/bull_suggestion_chip.dart';
import '../layout/gap.dart';
import '../theme/bull_icon.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';
import '../theme/bull_typography.dart';
import 'bull_bottom_sheet.dart';
import 'bull_sheet_content.dart';

/// Shared single-line note/label editor sheet across the app (Send, Receive,
/// Transaction Details). Open with [BullBottomSheet.show] (`avoidKeyboard: true`).
///
/// Requests focus on open so the sheet and system IME animate in one fluid
/// motion, displays earlier notes as filterable chips under the input, and
/// unfocuses cleanly on submit/close while the route freezes its bottom inset.
final class BullNoteSheet extends StatefulWidget {
  final String title;
  final String inputLabel;
  final String saveLabel;
  final ValueChanged<String> onSave;

  /// Visible placeholder. Defaults to the localized [inputLabel].
  final String? hintText;

  /// Initial note text when editing an existing value.
  final String? initialValue;

  /// Optional privacy disclosure rendered below the title (e.g. counterparty-
  /// visible notes on Receive).
  final String? disclosure;

  /// Previously used notes offered as quick chips under the field, ordered by
  /// relevance (most frequent first).
  final Future<Set<String>>? suggestionsFuture;

  /// Optional synchronous validator returning a localized error string when
  /// invalid, or null when valid.
  final String? Function(String value)? validator;

  /// Whether saving an empty (cleared) value is allowed.
  final bool allowEmpty;

  const BullNoteSheet({
    super.key,
    required this.title,
    required this.inputLabel,
    required this.saveLabel,
    required this.onSave,
    this.hintText,
    this.initialValue,
    this.disclosure,
    this.suggestionsFuture,
    this.validator,
    this.allowEmpty = false,
  });

  @override
  State<BullNoteSheet> createState() => _BullNoteSheetState();
}

final class _BullNoteSheetState extends State<BullNoteSheet> {
  late final TextEditingController _controller;
  final _focus = FocusNode(debugLabel: 'bull note');
  String? _error;

  String get _trimmed => _controller.text.trim();
  bool get _canSave =>
      _error == null && (widget.allowEmpty || _trimmed.isNotEmpty);

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue ?? '');
    _error = widget.validator?.call(_controller.text);
    _controller.addListener(_onTextChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  void _onTextChanged() {
    setState(() {
      _error = widget.validator?.call(_controller.text);
    });
  }

  @override
  void dispose() {
    _controller.removeListener(_onTextChanged);
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _save() {
    if (!_canSave) return;
    _focus.unfocus();
    widget.onSave(_trimmed);
  }

  void _close() {
    _focus.unfocus();
    Navigator.pop(context);
  }

  void _applySuggestion(String suggestion) {
    _controller.value = TextEditingValue(
      text: suggestion,
      selection: TextSelection.collapsed(offset: suggestion.length),
    );
  }

  Widget _buildSuggestions() {
    final future = widget.suggestionsFuture;
    if (future == null) return const SizedBox.shrink();
    return FutureBuilder<Set<String>>(
      future: future,
      builder: (context, snapshot) {
        final query = _trimmed.toLowerCase();
        final filtered = (snapshot.data ?? const <String>{})
            .where((label) => label.toLowerCase().startsWith(query))
            .take(12)
            .toList();
        final exactSingle =
            filtered.length == 1 && filtered.first.toLowerCase() == query;
        if (filtered.isEmpty || exactSingle) return const SizedBox.shrink();

        return Padding(
          padding: const EdgeInsets.only(top: BullSpacing.xs),
          child: Wrap(
            spacing: BullSpacing.xs,
            runSpacing: BullSpacing.xs,
            children: [
              for (final suggestion in filtered)
                BullSuggestionChip(
                  label: suggestion,
                  onPressed: () => _applySuggestion(suggestion),
                ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return BullSheetContent(
      title: widget.title,
      close: BullSheetCloseAction(
        tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
        onPressed: _close,
      ),
      body: Padding(
        padding: const EdgeInsets.symmetric(vertical: BullSpacing.sm),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.disclosure case final disclosure?) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: BullIcon(
                      BullIcons.infoOutline,
                      size: 16,
                      color: colors.textMuted,
                    ),
                  ),
                  const Gap(BullSpacing.xs),
                  Expanded(
                    child: Text(
                      disclosure,
                      maxLines: 3,
                      style: context.bullType.caption.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                  ),
                ],
              ),
              const Gap(BullSpacing.md),
            ],
            BullInputText(
              controller: _controller,
              focusNode: _focus,
              value: _controller.text,
              onChanged: (_) {},
              semanticLabel: widget.inputLabel,
              hint: widget.hintText ?? widget.inputLabel,
              maxLines: 1,
              onDone: (_) => _save(),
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
            _buildSuggestions(),
          ],
        ),
      ),
      footer: BullActionStack(
        primary: BullStackAction(
          label: widget.saveLabel,
          onPressed: _canSave ? _save : null,
        ),
      ),
    );
  }
}

import 'dart:math' as math;

import 'package:bull_ui/bull_ui.dart'
    show
        BullBottomSheet,
        BullButton,
        BullFadingLinearProgress,
        BullIcon,
        BullIcons,
        BullInlineIconButton,
        BullInputText,
        BullSpacing,
        BullSuggestionChip,
        BullThemeX,
        BullTypographyX,
        Gap;
import 'package:go_router/go_router.dart';
import 'package:label_editor/src/domain/note_violation_to_label_failure.dart';
import 'package:labels/labels.dart';
import 'package:material_ui/material_ui.dart';

import 'label_editor_feature.dart' show labelEditorRouteName;
import 'label_editor_l10n.dart';
import 'presentation/label_failure_l10n.dart';

/// Shared bottom-sheet editor for user-entered annotations on payment
/// entities. Two distinct semantic modes are exposed via static factories:
///
/// - [LabelEditor.note] — the value is **counterparty-visible**
///   (BIP21 `message=`, lightning swap description, etc.). Always renders
///   a privacy disclosure so the user knows the value will leave the device.
/// - [LabelEditor.label] — the value is a **private local
///   annotation** (transaction tag, address bookmark). No disclosure.
///
/// Both factories return the trimmed string when the user saves, or `null`
/// on dismiss/cancel. Caller is responsible for persisting the result
/// (typically via a bloc/cubit that calls `Labels.store`).
abstract final class LabelEditor {
  /// Opens the BIP-329 label management page.
  static Future<void> open(BuildContext context) =>
      context.pushNamed<void>(labelEditorRouteName);

  /// The localized validation error for an inline note, or null if valid.
  static String? validateNote(BuildContext context, String value) =>
      _validateNote(value)?.toTranslated(context);

  /// Open the sheet for a counterparty-visible note. The disclosure copy is
  /// resolved from `context.labelLoc.noteVisibleToSenderNotice`.
  static Future<String?> note(
    BuildContext context, {
    required String title,
    String? initialValue,
    Future<Set<String>>? suggestionsFuture,
    String? hint,
  }) {
    return _show(
      context,
      title: title,
      initialValue: initialValue,
      suggestionsFuture: suggestionsFuture,
      hint: hint,
      disclosure: context.labelLoc.noteVisibleToSenderNotice,
      allowEmpty: true,
    );
  }

  /// Open the sheet for a private local label. No disclosure is shown.
  ///
  /// [allowEmpty] lets the user save an empty value to remove a label that
  /// is optional, such as a payment note.
  static Future<String?> label(
    BuildContext context, {
    required String title,
    String? initialValue,
    Future<Set<String>>? suggestionsFuture,
    String? hint,
    bool allowEmpty = false,
  }) {
    return _show(
      context,
      title: title,
      initialValue: initialValue,
      suggestionsFuture: suggestionsFuture,
      hint: hint,
      disclosure: null,
      allowEmpty: allowEmpty,
    );
  }

  static Future<String?> _show(
    BuildContext context, {
    required String title,
    String? initialValue,
    Future<Set<String>>? suggestionsFuture,
    String? hint,
    String? disclosure,
    required bool allowEmpty,
  }) {
    return BullBottomSheet.show<String>(
      context: context,
      child: _LabelEntryBottomSheet(
        title: title,
        initialValue: initialValue,
        suggestionsFuture: suggestionsFuture,
        hint: hint,
        disclosure: disclosure,
        allowEmpty: allowEmpty,
      ),
    );
  }
}

class _LabelEntryBottomSheet extends StatefulWidget {
  const _LabelEntryBottomSheet({
    required this.title,
    this.initialValue,
    this.suggestionsFuture,
    this.hint,
    this.disclosure,
    this.allowEmpty = false,
  });

  final String title;
  final String? initialValue;
  final Future<Set<String>>? suggestionsFuture;
  final String? hint;

  /// Privacy notice rendered under the title when non-null.
  /// Set by [LabelEditor.note]; null for [LabelEditor.label].
  final String? disclosure;
  final bool allowEmpty;

  @override
  State<_LabelEntryBottomSheet> createState() => _LabelEntryBottomSheetState();
}

class _LabelEntryBottomSheetState extends State<_LabelEntryBottomSheet> {
  late final TextEditingController _controller;
  final _focus = FocusNode(debugLabel: 'label entry');
  LabelFailure? _failure;

  String get _trimmed => _controller.text.trim();
  bool get _canSave =>
      _failure == null && (widget.allowEmpty || _trimmed.isNotEmpty);

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue ?? '');
    _controller.addListener(_revalidate);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _revalidate() {
    setState(() {
      _failure = _validateNote(_controller.text);
    });
  }

  void _save() {
    if (!_canSave) return;
    context.pop(_trimmed);
  }

  void _applySuggestion(String suggestion) {
    _controller.value = TextEditingValue(
      text: suggestion,
      selection: TextSelection.collapsed(offset: suggestion.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final inputHint = widget.hint ?? context.labelLoc.receiveEnterHere;

    // The note sheet of the redesign (prototype `r-options`): a title on the
    // left with Close, a white field, earlier notes as chips under it, and
    // one uppercase action. The same sheet serves every note in the app.
    return Padding(
      // max(): the keyboard inset already covers the home-indicator area
      // when open; when closed, the indicator inset keeps the save button
      // off the screen edge.
      padding: EdgeInsets.fromLTRB(
        BullSpacing.page,
        0,
        BullSpacing.page,
        math.max(
          MediaQuery.of(context).viewInsets.bottom,
          MediaQuery.of(context).viewPadding.bottom,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  namesRoute: true,
                  child: Text(widget.title, style: context.bullType.sheetTitle),
                ),
              ),
              BullInlineIconButton(
                onPressed: () => context.pop(),
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                icon: const BullIcon(BullIcons.close),
              ),
            ],
          ),
          if (widget.disclosure case final disclosure?) ...[
            const Gap(BullSpacing.xxs),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: BullIcon(
                    BullIcons.infoOutline,
                    size: 16,
                    color: context.bull.textMuted,
                  ),
                ),
                const Gap(BullSpacing.xs),
                Expanded(
                  child: Text(
                    disclosure,
                    maxLines: 3,
                    style: context.bullType.caption.copyWith(
                      color: context.bull.textMuted,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const Gap(BullSpacing.md),
          BullInputText(
            controller: _controller,
            focusNode: _focus,
            value: _controller.text,
            onChanged: (_) {},
            semanticLabel: widget.title,
            hint: inputHint,
            // Notes are one line: the field offers no line break.
            maxLines: 1,
            onDone: (_) => _save(),
          ),
          if (_failure case final failure?) ...[
            const Gap(BullSpacing.xxs),
            Text(
              failure.toTranslated(context),
              style: context.bullType.label.copyWith(
                fontWeight: FontWeight.w400,
                color: context.bull.error,
              ),
            ),
          ],
          if (widget.suggestionsFuture != null) _buildSuggestionsBlock(),
          const Gap(BullSpacing.lg),
          BullButton.primary(
            label: context.labelLoc.receiveSave,
            uppercase: true,
            onPressed: (!_canSave) ? null : _save,
          ),
          const Gap(BullSpacing.md),
        ],
      ),
    );
  }

  /// Earlier notes matching what is typed, as chips that fill the field
  /// (the same chips as the Receive note). Nothing shows once the field
  /// holds the only match.
  Widget _buildSuggestionsBlock() {
    return FutureBuilder<Set<String>>(
      future: widget.suggestionsFuture,
      builder: (context, snapshot) {
        final loading = snapshot.connectionState == ConnectionState.waiting;
        final query = _trimmed.toLowerCase();
        final filtered = (snapshot.data ?? const <String>{})
            .where((l) => !LabelSystem.isSystemLabel(l))
            .where((l) => l.toLowerCase().startsWith(query))
            .toList();
        final exactSingle =
            filtered.length == 1 && filtered.first.toLowerCase() == query;
        final showChips = filtered.isNotEmpty && !exactSingle;

        if (!loading && !showChips) return const SizedBox.shrink();

        return Padding(
          padding: const EdgeInsets.only(top: BullSpacing.xxs),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (loading) BullFadingLinearProgress(trigger: true),
              if (showChips)
                Wrap(
                  spacing: BullSpacing.xs,
                  children: [
                    for (final suggestion in filtered)
                      BullSuggestionChip(
                        label: suggestion,
                        onPressed: () => _applySuggestion(suggestion),
                      ),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }
}

LabelFailure? _validateNote(String value) {
  final violation = NoteValidator.validate(value);
  return violation == null ? null : mapNoteViolationToLabelFailure(violation);
}

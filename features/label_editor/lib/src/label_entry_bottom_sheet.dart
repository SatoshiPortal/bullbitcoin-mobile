import 'package:bull_ui/bull_ui.dart'
    show BullBottomSheet, BullLabelChange, BullNoteSheet;
import 'package:label_editor_pages/label_editor_pages.dart'
    show LabelsManageSheet;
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
/// - [LabelEditor.label] — the value is **private local
///   annotation** (transaction tag, address bookmark). No disclosure.
///
/// Both factories delegate their visual presentation to [BullNoteSheet] so
/// every note editor across the app shares identical keyboard handling,
/// deferred focus, and suggestion chips.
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

  /// Open the sheet that shows, adds and removes the private labels of one
  /// thing: a receive address, a coin, a transaction.
  ///
  /// The caller stores each change through [onAdd] and [onRemove], which
  /// resolve to whether it was kept. System labels are never offered.
  static Future<void> manage(
    BuildContext context, {
    required List<String> labels,
    required BullLabelChange onAdd,
    required BullLabelChange onRemove,
    Future<Set<String>>? suggestionsFuture,
  }) {
    final offered = suggestionsFuture?.then(
      (labels) => {
        for (final label in labels)
          if (!LabelSystem.isSystemLabel(label)) label,
      },
    );
    return LabelsManageSheet.show(
      context,
      labels: [
        for (final label in labels)
          if (!LabelSystem.isSystemLabel(label)) label,
      ],
      suggestionsFuture: offered,
      validator: (value) => validateNote(context, value),
      onAdd: onAdd,
      onRemove: onRemove,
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
    final filteredSuggestions = suggestionsFuture?.then(
      (labels) => {
        for (final label in labels)
          if (!LabelSystem.isSystemLabel(label)) label,
      },
    );
    return BullBottomSheet.show<String>(
      context: context,
      avoidKeyboard: true,
      child: Builder(
        builder: (sheetContext) => BullNoteSheet(
          title: title,
          inputLabel: title,
          hintText: hint ?? sheetContext.labelLoc.receiveEnterHere,
          saveLabel: sheetContext.labelLoc.receiveSave,
          initialValue: initialValue,
          disclosure: disclosure,
          suggestionsFuture: filteredSuggestions,
          allowEmpty: allowEmpty,
          validator: (value) => validateNote(sheetContext, value),
          onSave: (note) => sheetContext.pop(note),
        ),
      ),
    );
  }
}

LabelFailure? _validateNote(String value) {
  final violation = NoteValidator.validate(value);
  return violation == null ? null : mapNoteViolationToLabelFailure(violation);
}

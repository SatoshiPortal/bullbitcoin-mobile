import 'package:bull_ui/bull_ui.dart' show BullLabelChange;
import 'package:label_editor_pages/label_editor_pages.dart'
    show LabelsManageSheet;
import 'package:go_router/go_router.dart';
import 'package:label_editor/src/domain/note_violation_to_label_failure.dart';
import 'package:labels/labels.dart';
import 'package:material_ui/material_ui.dart';

import 'label_editor_feature.dart' show labelEditorRouteName;
import 'presentation/label_failure_l10n.dart';

abstract final class LabelEditor {
  /// Opens the BIP-329 label management page.
  static Future<void> open(BuildContext context) =>
      context.pushNamed<void>(labelEditorRouteName);

  /// The localized validation error for an inline note, or null if valid.
  static String? validateNote(BuildContext context, String value) =>
      _validateNote(value)?.toTranslated(context);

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
}

LabelFailure? _validateNote(String value) {
  final violation = NoteValidator.validate(value);
  return violation == null ? null : mapNoteViolationToLabelFailure(violation);
}

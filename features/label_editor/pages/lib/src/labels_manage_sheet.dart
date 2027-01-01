import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/l10n/label_editor_localizations.dart';

/// The sheet that shows, adds and removes the private labels of one thing: a
/// receive address, a coin, a transaction. The caller stores each change
/// through [onAdd] and [onRemove]; a change that was not kept is reported.
abstract final class LabelsManageSheet {
  static Future<void> show(
    BuildContext context, {
    required List<String> labels,
    required BullLabelChange onAdd,
    required BullLabelChange onRemove,
    Future<Set<String>>? suggestionsFuture,
    String? Function(String value)? validator,
  }) => BullBottomSheet.show<void>(
    context: context,
    avoidKeyboard: true,
    child: Builder(
      builder: (sheetContext) {
        final loc = LabelEditorLocalizations.of(sheetContext);
        Future<bool> reported(Future<bool> change) async {
          final kept = await change;
          if (!kept && sheetContext.mounted) {
            BullSnackBar.show(sheetContext, message: loc.labelsChangeFailed);
          }
          return kept;
        }

        return BullLabelsSheet(
          title: loc.labelsManageTitle,
          inputLabel: loc.labelsNewLabelHint,
          addLabel: loc.labelsAdd,
          doneLabel: loc.labelsDone,
          suggestionsTitle: loc.labelsYourLabels,
          removeTooltip: loc.labelsRemoveLabel,
          labels: labels,
          suggestionsFuture: suggestionsFuture,
          validator: validator,
          onAdd: (label) => reported(onAdd(label)),
          onRemove: (label) => reported(onRemove(label)),
        );
      },
    ),
  );
}

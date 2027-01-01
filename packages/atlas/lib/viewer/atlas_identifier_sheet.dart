import 'package:bull_ui/bull_ui.dart' show BullUiLocalizations, BullValueAction;
import 'package:material_ui/material_ui.dart' show BuildContext;

List<BullValueAction> atlasIdentifierActions(BuildContext context) {
  final copy = BullUiLocalizations.of(context);
  return [
    BullValueAction(label: copy.viewerViewInExplorer, onPressed: () {}),
    BullValueAction(label: copy.txDetailsShare, onPressed: () {}),
  ];
}

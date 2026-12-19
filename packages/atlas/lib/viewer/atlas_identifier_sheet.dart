import 'package:bull_ui/bull_ui.dart'
    show BullIdentifierSheet, BullUiLocalizations;
import 'package:material_ui/material_ui.dart';

/// Opens the shared identifier sheet without sharing or leaving the viewer.
void showAtlasIdentifier(
  BuildContext context, {
  required String title,
  required String value,
}) {
  final copy = BullUiLocalizations.of(context);
  BullIdentifierSheet.show(
    context,
    title: title,
    value: value,
    copyLabel: MaterialLocalizations.of(context).copyButtonLabel,
    copiedMessage: copy.copiedToClipboard,
    shareLabel: copy.txDetailsShare,
    onShare: () {},
    explorerLabel: copy.viewerViewInExplorer,
    onExplorer: () {},
  );
}

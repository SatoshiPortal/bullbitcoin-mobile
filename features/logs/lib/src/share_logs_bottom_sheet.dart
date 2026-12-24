import 'package:logs_pages/logs_pages.dart';
import 'package:material_ui/material_ui.dart';

Future<void> showLogsShareSheet({
  required BuildContext context,
  required VoidCallback onShare,
  required VoidCallback onExport,
}) async {
  await showLogsSettingsSheet(
    context,
    LogsShareContent(
      onShare: () {
        Navigator.of(context).pop();
        onShare();
      },
      onExport: () {
        Navigator.of(context).pop();
        onExport();
      },
    ),
  );
}

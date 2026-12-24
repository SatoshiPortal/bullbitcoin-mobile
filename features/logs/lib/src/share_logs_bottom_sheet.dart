import 'package:bull_logs/generated/l10n/logs_localizations.dart';
import 'package:logs_pages/logs_pages.dart'
    show LogsShareContent, showLogsSettingsSheet;
import 'package:material_ui/material_ui.dart';

Future<void> showLogsShareSheet({
  required BuildContext context,
  required VoidCallback onShare,
  required VoidCallback onExport,
}) async {
  final loc = LogsLocalizations.of(context);
  await showLogsSettingsSheet(
    context,
    LogsShareContent(
      shareLabel: loc.logsShareOptionShare,
      exportLabel: loc.logsShareOptionExport,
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

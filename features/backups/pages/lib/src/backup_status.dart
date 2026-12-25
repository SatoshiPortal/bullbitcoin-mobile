import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/backups_localizations.dart';

enum BackupPageStatus {
  tested,
  notTested,
  unknown;

  String label(BackupsLocalizations copy) => switch (this) {
    tested => copy.backupSettingsTested,
    notTested => copy.backupSettingsNotTested,
    unknown => copy.coreScreensUnknown,
  };

  BullStatusTone get tone => switch (this) {
    tested => BullStatusTone.success,
    notTested => BullStatusTone.error,
    unknown => BullStatusTone.warning,
  };
}

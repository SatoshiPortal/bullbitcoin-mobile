import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/widgets.dart';

import '../../generated/l10n/backup_metadata_localizations.dart';
import '../data/data_backup_availability.dart';

/// The single switch that offers Data backup everywhere in the app.
class DataBackupFlagRow extends StatelessWidget {
  final DataBackupAvailability availability;

  const DataBackupFlagRow({super.key, required this.availability});

  @override
  Widget build(BuildContext context) {
    final l10n = BackupMetadataLocalizations.of(context);
    return ValueListenableBuilder<bool>(
      valueListenable: availability.developerOptions,
      builder: (context, developerOptions, _) => !developerOptions
          ? const SizedBox.shrink()
          : ValueListenableBuilder<bool>(
              valueListenable: availability.listenable,
              builder: (context, _, _) => BullListRow(
                title: l10n.dataBackupFlagTitle,
                subtitle: l10n.dataBackupFlagDetail,
                trailing: BullSwitch(
                  value: availability.enabled,
                  semanticLabel: l10n.dataBackupFlagTitle,
                  onChanged: (value) => availability.setEnabled(value),
                ),
              ),
            ),
    );
  }
}

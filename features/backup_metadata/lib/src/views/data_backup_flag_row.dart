import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart' show SettingsListRow;
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Icons;
import 'package:primitives/primitives.dart';

import '../../generated/l10n/backup_metadata_localizations.dart';
import '../data/data_backup_availability.dart';
import '../presentation/backup_metadata_failure_l10n.dart';

/// The single switch that offers Data backup everywhere in the app.
class DataBackupFlagRow extends StatefulWidget {
  final DataBackupAvailability availability;

  const DataBackupFlagRow({super.key, required this.availability});

  @override
  State<DataBackupFlagRow> createState() => _DataBackupFlagRowState();
}

class _DataBackupFlagRowState extends State<DataBackupFlagRow> {
  bool _saving = false;

  Future<void> _change(bool value) async {
    if (_saving) return;
    setState(() => _saving = true);
    final result = await widget.availability.setEnabled(value);
    if (!mounted) return;
    setState(() => _saving = false);
    if (result case Err(:final failure)) {
      BullSnackBar.show(context, message: failure.toTranslated(context));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = BackupMetadataLocalizations.of(context);
    final availability = widget.availability;
    return ValueListenableBuilder<bool>(
      valueListenable: availability.developerOptions,
      builder: (context, developerOptions, _) => !developerOptions
          ? const SizedBox.shrink()
          : ValueListenableBuilder<bool>(
              valueListenable: availability.listenable,
              builder: (context, _, _) => SettingsListRow(
                icon: Icons.cloud_sync_outlined,
                title: l10n.dataBackupFlagTitle,
                subtitle: l10n.dataBackupFlagDetail,
                trailing: BullSwitch(
                  value: availability.enabled,
                  semanticLabel: l10n.dataBackupFlagTitle,
                  onChanged: _saving ? null : _change,
                ),
              ),
            ),
    );
  }
}

import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:recoverbull_pages/recoverbull_pages.dart'
    show
        RecoverBullSettingsData,
        RecoverBullSettingsPage,
        RecoverBullUnknownMonitoringNotice;
import 'package:material_ui/material_ui.dart';

class BackupRecoverBullFrame extends StatelessWidget {
  const BackupRecoverBullFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => RecoverBullSettingsPage(
      data: RecoverBullSettingsData(
        url: 'http://example.onion',
        canEdit: true,
        monitoringEnabled:
            AtlasFixtureVariants.of(context, entry.id) != 'monitoring-off',
      ),
      monitoringPanel: const RecoverBullUnknownMonitoringNotice(),
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'backup-settings'),
      onOpenTorSettings: () => AtlasLink.open(context, 'settings-tor'),
      onMonitoringChanged: (value) => AtlasFixtureVariants.select(
        context,
        entry.id,
        value ? 'monitoring-on' : 'monitoring-off',
      ),
      onSave: (_) async => true,
      onLearnMore: () {},
    ),
  );
}

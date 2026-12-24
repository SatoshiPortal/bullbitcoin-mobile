import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:recoverbull_pages/recoverbull_pages.dart'
    show
        RecoverBullSettingsCopy,
        RecoverBullSettingsData,
        RecoverBullSettingsPage;

class BackupRecoverBullFrame extends StatelessWidget {
  const BackupRecoverBullFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (_) => const _SettingsFixture(),
  );
}

class _SettingsFixture extends StatefulWidget {
  const _SettingsFixture();

  @override
  State<_SettingsFixture> createState() => _SettingsFixtureState();
}

class _SettingsFixtureState extends State<_SettingsFixture> {
  String _url = 'http://example.onion';
  bool _monitoring = true;

  @override
  Widget build(BuildContext context) => RecoverBullSettingsPage(
    data: RecoverBullSettingsData(
      url: _url,
      canEdit: true,
      monitoringEnabled: _monitoring,
    ),
    copy: const RecoverBullSettingsCopy(
      title: 'Recoverbull Settings',
      tor: 'Tor Settings',
      serverUrl: 'Key Server URL',
      urlHint: 'http://example.onion',
      edit: 'Edit',
      monitoring: 'Backup monitoring',
      cancel: 'Cancel',
      save: 'Save',
      learnMore: 'Learn more about RecoverBull',
    ),
    monitoringPanel: BullText(
      'Backup activity coverage is unknown. Monitoring is advisory and cannot confirm that your backup is safe.',
      style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
    ),
    onBack: () => AtlasLink.back(context, fallbackEntryId: 'backup-settings'),
    onOpenTorSettings: () => AtlasLink.open(context, 'settings-tor'),
    onMonitoringChanged: (value) => setState(() => _monitoring = value),
    validateUrl: (value) =>
        value == null || value.trim().isEmpty ? 'Enter a key server URL' : null,
    onSave: (url) async {
      setState(() => _url = url);
      return true;
    },
    onLearnMore: () {},
  );
}

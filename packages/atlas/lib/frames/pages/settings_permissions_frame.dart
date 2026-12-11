import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show Icons;

class SettingsPermissionsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SettingsPermissionsFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => const _PermissionsFixture(),
  );
}

class _PermissionsFixture extends StatefulWidget {
  const _PermissionsFixture();

  @override
  State<_PermissionsFixture> createState() => _PermissionsFixtureState();
}

class _PermissionsFixtureState extends State<_PermissionsFixture> {
  bool statistics = false;
  bool reports = false;
  bool background = true;
  bool notifications = false;

  void _openSystemSettings() => BullSnackBar.show(
    context,
    message: 'System settings are only available on the device.',
  );

  @override
  Widget build(BuildContext context) => PermissionsPage(
    title: 'Permissions',
    onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
    consents: [
      MergeSemantics(
        child: BullSettingsEntryItem(
          icon: Icons.bar_chart,
          title: 'Share usage statistics',
          subtitle: 'A daily signal that counts active users.',
          trailing: BullSwitch(
            value: statistics,
            onChanged: (value) => setState(() => statistics = value),
          ),
        ),
      ),
      MergeSemantics(
        child: BullSettingsEntryItem(
          icon: Icons.bug_report_outlined,
          title: 'Send error reports',
          subtitle: 'Send anonymized error reports and diagnostic logs to help fix issues.',
          trailing: BullSwitch(
            value: reports,
            onChanged: (value) => setState(() => reports = value),
          ),
        ),
      ),
    ],
    backgroundTasks: BackgroundPermissionsSection(
      backgroundTitle: 'Background Tasks',
      notificationsTitle: 'Notifications',
      enabled: background,
      allowed: notifications,
      blockedMessage: notifications
          ? null
          : 'Notifications are blocked in system settings.',
      openSettingsLabel: 'Open system settings',
      onBackgroundChanged: (value) => setState(() => background = value),
      onNotificationsChanged: (value) =>
          value ? setState(() => notifications = true) : _openSystemSettings(),
      onOpenSettings: _openSystemSettings,
    ),
  );
}

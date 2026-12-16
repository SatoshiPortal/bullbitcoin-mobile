import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_notice.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show Icons, StatefulBuilder;

class SettingsPermissionsFrame extends StatefulWidget {
  final AtlasEntry entry;

  const SettingsPermissionsFrame({required this.entry, super.key});

  @override
  State<SettingsPermissionsFrame> createState() =>
      _SettingsPermissionsFrameState();
}

class _SettingsPermissionsFrameState extends State<SettingsPermissionsFrame> {
  bool statistics = false;
  bool reports = false;
  bool background = true;
  bool notifications = false;

  void _openSystemSettings(BuildContext context) => showAtlasNotice(
    context,
    'System settings are only available on the device.',
  );

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (context) => StatefulBuilder(
      builder: (context, setPageState) => PermissionsPage(
        title: 'Permissions',
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
        consents: [
          PermissionConsentRow(
            icon: Icons.bar_chart,
            title: 'Share usage statistics',
            subtitle: 'A daily signal that counts active users.',
            value: statistics,
            onChanged: (value) {
              setPageState(() => statistics = value);
              showAtlasNotice(
                context,
                'Close and reopen the app to apply this change.',
              );
            },
          ),
          PermissionConsentRow(
            icon: Icons.bug_report_outlined,
            title: 'Send error reports',
            subtitle: 'Send anonymized error reports and diagnostic logs to help fix issues.',
            value: reports,
            onChanged: (value) => setPageState(() => reports = value),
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
          onBackgroundChanged: (value) =>
              setPageState(() => background = value),
          onNotificationsChanged: (value) => value
              ? setPageState(() => notifications = true)
              : _openSystemSettings(context),
          onOpenSettings: () => _openSystemSettings(context),
        ),
      ),
    ),
  );
}

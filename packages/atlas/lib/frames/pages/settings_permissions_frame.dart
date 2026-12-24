import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_notice.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:settings_pages/settings_pages.dart'
    show
        BackgroundPermissionsSection,
        PermissionConsentRow,
        PermissionsPage,
        showErrorReportingConsent,
        showRestartRequiredDialog,
        showSettingsFeedback;
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show Icons, StateSetter, StatefulBuilder;

class SettingsPermissionsFrame extends StatefulWidget {
  final AtlasEntry entry;

  const SettingsPermissionsFrame({required this.entry, super.key});

  @override
  State<SettingsPermissionsFrame> createState() =>
      _SettingsPermissionsFrameState();
}

class _SettingsPermissionsFrameState extends State<SettingsPermissionsFrame> {
  static const _restart = 'Close and reopen the app to apply this change.';
  bool statistics = false;
  bool reports = false;
  bool background = true;
  bool notifications = false;

  Future<void> _setReports(
    BuildContext context,
    StateSetter updatePage,
    bool value,
  ) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    if (value) {
      final accepted = await showErrorReportingConsent(
        context,
        title: 'Error Reporting Program',
        paragraphs: const [
          (
            text: 'Help us improve Bull by contributing to our error reporting program.',
            emphasized: false,
          ),
          (
            text: 'Bull Bitcoin sends minimized error reports containing app version, device and operating-system metadata, and a random installation identifier when something breaks. Wallet and transaction payloads are removed. The app may also send diagnostic logs.',
            emphasized: true,
          ),
          (
            text: 'This lets us see how many users each bug affects and prioritize fixes accordingly, without it, we have no way to measure impact.',
            emphasized: false,
          ),
          (
            text: "Reports go only to Bull's server, never to third parties.",
            emphasized: false,
          ),
          (
            text:
                'Bull Bitcoin is open source, so you can verify what is sent.',
            emphasized: true,
          ),
        ],
        cancelLabel: 'Cancel',
        acceptLabel: 'Accept',
      );
      if (accepted != true || !mounted || !navigator.mounted) return;
    }
    if (!context.mounted) return;
    updatePage(() => reports = value);
    await showRestartRequiredDialog(
      navigator.context,
      title: 'Restart required',
      message: _restart,
      closeLabel: 'Close the app',
      onClose: navigator.pop,
    );
  }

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
              showSettingsFeedback(context, message: _restart);
            },
          ),
          PermissionConsentRow(
            icon: Icons.bug_report_outlined,
            title: 'Send error reports',
            subtitle: 'Send anonymized error reports and diagnostic logs to help fix issues.',
            value: reports,
            onChanged: (value) => _setReports(context, setPageState, value),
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

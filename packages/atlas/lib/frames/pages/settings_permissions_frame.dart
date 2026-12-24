import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_notice.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/settings_state_fixture.dart';
import 'package:settings_pages/settings_pages.dart'
    show
        SettingsLocalizations,
        BackgroundPermissionsSection,
        PermissionConsentRow,
        PermissionsPage,
        showErrorReportingConsent,
        showRestartRequiredDialog,
        showSettingsFeedback;
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show Icons;

class SettingsPermissionsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SettingsPermissionsFrame({required this.entry, super.key});

  Future<void> _setReports(
    BuildContext context,
    ValueChanged<bool> updateReports,
    bool value,
  ) async {
    final copy = SettingsLocalizations.of(context);
    final navigator = Navigator.of(context, rootNavigator: true);
    if (value) {
      final accepted = await showErrorReportingConsent(
        context,
        title: copy.errorReportingProgramTitle,
        paragraphs: [
          (text: copy.errorReportingProgramDescriptionP1, emphasized: false),
          (text: copy.errorReportingProgramDescriptionP2, emphasized: true),
          (text: copy.errorReportingProgramDescriptionP3, emphasized: false),
          (text: copy.errorReportingProgramDescriptionP4, emphasized: false),
          (text: copy.errorReportingProgramDescriptionP5, emphasized: true),
        ],
        cancelLabel: copy.walletDeletionConfirmationCancelButton,
        acceptLabel: copy.errorReportingAcceptButton,
      );
      if (accepted != true || !navigator.mounted) return;
    }
    if (!context.mounted) return;
    updateReports(value);
    await showRestartRequiredDialog(
      navigator.context,
      title: copy.networkRestartDialogTitle,
      message: copy.errorReportingRestartSnackbar,
      closeLabel: copy.networkRestartDialogAction,
      onClose: navigator.pop,
    );
  }

  void _openSystemSettings(BuildContext context) => showAtlasNotice(
    context,
    'System settings are only available on the device.',
  );

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final copy = SettingsLocalizations.of(context);
      final state = SettingsStateFixture.read(context, entry.id);
      final notifications = state['notifications'] == 'on';
      void select(String key, bool value) => SettingsStateFixture.select(
        context,
        entry.id,
        state,
        {key: SettingsStateFixture.flag(value)},
      );
      return PermissionsPage(
        title: copy.permissionsTitle,
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
        consents: [
          PermissionConsentRow(
            icon: Icons.bar_chart,
            title: copy.statisticsConsentTitle,
            subtitle: copy.statisticsConsentDescription,
            value: state['statistics'] == 'on',
            onChanged: (value) {
              select('statistics', value);
              showSettingsFeedback(
                context,
                message: copy.errorReportingRestartSnackbar,
              );
            },
          ),
          PermissionConsentRow(
            icon: Icons.bug_report_outlined,
            title: copy.errorReportingConsentTitle,
            subtitle: copy.errorReportingConsentDescription,
            value: state['reports'] == 'on',
            onChanged: (value) => _setReports(
              context,
              (value) => select('reports', value),
              value,
            ),
          ),
        ],
        backgroundTasks: BackgroundPermissionsSection(
          backgroundTitle: copy.backgroundTasksTitle,
          notificationsTitle: copy.notificationsTitle,
          enabled: state['background'] == 'on',
          allowed: notifications,
          blockedMessage: notifications
              ? null
              : copy.notificationsBlockedMessage,
          openSettingsLabel: copy.openSystemSettings,
          onBackgroundChanged: (value) => select('background', value),
          onNotificationsChanged: (value) => value
              ? select('notifications', true)
              : _openSystemSettings(context),
          onOpenSettings: () => _openSystemSettings(context),
        ),
      );
    },
  );
}

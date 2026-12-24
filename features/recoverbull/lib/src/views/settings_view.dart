import 'package:bull_ui/bull_ui.dart';
import 'package:recoverbull_pages/recoverbull_pages.dart'
    show
        RecoverBullSettingsCopy,
        RecoverBullSettingsData,
        RecoverBullSettingsPage;
import 'package:flutter_bloc/flutter_bloc.dart';

import '../domain/recoverbull_server_url.dart';
import '../domain/usecases/manage_backup_settings_usecase.dart';
import '../l10n/context_localizations.dart';
import '../presentation/recoverbull_failure_l10n.dart';
import '../presentation/vault_flow_cubit.dart';
import '../recoverbull_flow_navigator.dart';
import '../widgets/backup_monitoring_panel.dart';
import 'server_confirmation_view.dart';

/// Key-server URL and attempt monitoring.
class SettingsView extends StatelessWidget {
  const SettingsView({super.key});

  String? _validateUrl(BuildContext context, String? value) {
    if (value == null || value.isEmpty) {
      return context.loc.recoverbullSettingsUrlRequired;
    }
    final uri = Uri.tryParse(value.trim());
    if (uri == null) return context.loc.recoverbullSettingsUrlInvalid;
    if (uri.scheme != 'http') {
      return context.loc.recoverbullSettingsUrlMustBeHttp;
    }
    if (!isValidRecoverBullServerUrl(uri)) {
      return context.loc.recoverbullSettingsUrlMustBeOnion;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final scope = RecoverBullFlowScope.of(context);
    final monitoring = scope.presentation.monitoring;
    final cubit = context.watch<VaultFlowCubit>();
    final state = cubit.state;
    final settings = state.settings;
    final loc = context.loc;
    return RecoverBullSettingsPage(
      data: RecoverBullSettingsData(
        url: settings?.server.toString() ?? '',
        canEdit: settings?.serverEditable ?? false,
        busy: state.busy,
        monitoringEnabled: settings?.monitoringEnabled,
        failure: state.failure?.toTranslated(context),
      ),
      copy: RecoverBullSettingsCopy(
        title: loc.recoverbullSettingsTitle,
        tor: loc.torTitle,
        serverUrl: loc.recoverbullSettingsKeyServerUrl,
        urlHint: loc.recoverbullSettingsUrlHint,
        edit: loc.recoverbullSettingsEdit,
        monitoring: loc.recoverbullMonitoringTitle,
        cancel: loc.recoverbullSettingsCancel,
        save: loc.recoverbullSettingsSave,
        learnMore: loc.recoverbullLearnMore,
      ),
      monitoringPanel: monitoring == null
          ? null
          : BackupMonitoringPanel(cubit: monitoring),
      onBack: () => recoverBullBack(context),
      onOpenTorSettings: scope.onOpenTorSettings,
      onLearnMore: openRecoverBullWebsite,
      onMonitoringChanged: state.busy
          ? null
          : (value) => cubit.settings(SetBackupMonitoring(value)),
      validateUrl: (value) => _validateUrl(context, value),
      onSave: (url) async {
        await cubit.settings(ChangeBackupServer(url));
        return cubit.state.failure == null;
      },
    );
  }
}

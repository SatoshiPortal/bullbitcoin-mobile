import 'package:settings/src/l10n.dart';
import 'package:settings/src/presentation/bloc/settings_cubit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:settings_pages/settings_pages.dart'
    show confirmSettingsChangeInSheet;
import 'package:bull_ui/bull_ui.dart' show BullSwitch;
import 'package:flutter_bloc/flutter_bloc.dart';

class DevModeSwitch extends StatelessWidget {
  const DevModeSwitch({super.key});

  Future<void> _confirm(BuildContext context, bool enable) async {
    final loc = context.loc;
    final confirmed = await confirmSettingsChangeInSheet(
      context,
      title: enable
          ? loc.appSettingsDevModeTitle
          : loc.settingsExperimentalOffTitle,
      message: enable
          ? loc.settingsDevModeWarningMessage
          : loc.settingsExperimentalOffMessage,
      confirmLabel: enable
          ? loc.settingsDevModeUnderstandButton
          : loc.settingsExperimentalTurnOff,
      cancelLabel: loc.errorReportingCancelButton,
    );
    if (!confirmed || !context.mounted) return;
    final cubit = context.read<SettingsCubit>();
    if (cubit.state.isSuperuser == true) {
      await cubit.toggleDevMode(enable);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDevModeEnabled =
        context.watch<SettingsCubit>().state.isDevModeEnabled ?? false;

    return BullSwitch(
      value: isDevModeEnabled,
      onChanged: (value) => _confirm(context, value),
    );
  }
}

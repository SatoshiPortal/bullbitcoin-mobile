import 'package:access/src/access_l10n.dart';
import 'package:access/src/presentation/access_failure_l10n.dart';
import 'package:access/src/presentation/bloc/pin_code_setting_bloc.dart';
import 'package:access_pages/access_pages.dart' show PinSettingsPage;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class PinSettingsView extends StatelessWidget {
  /// Opens the wallet backup, shown while a backup is required first.
  final VoidCallback onBackUp;

  const PinSettingsView({super.key, required this.onBackUp});

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<PinCodeSettingBloc>();
    final state = context.watch<PinCodeSettingBloc>().state;
    final isPinCodeSet = state.isPinCodeSet;
    final backupRequired = state.status == PinCodeSettingStatus.backupRequired;
    final loc = context.loc;

    return PinSettingsPage(
      title: loc.pinCodeSecurityPinTitle,
      heading: loc.pinCodeManageTitle,
      description: loc.pinCodeCreateDescription,
      editLabel: isPinCodeSet
          ? loc.pinCodeChangeButton
          : loc.pinCodeCreateButton,
      removeLabel: loc.pinCodeRemoveButton,
      backupLabel: loc.backupSettingsStartBackup,
      backupWarning: backupRequired
          ? state.failure?.toTranslated(context) ??
                loc.pinCodeBackupRequiredWarning
          : null,
      onBack: () => context.pop(),
      onEdit: backupRequired ? null : () => bloc.add(const PinCodeCreate()),
      onRemove: isPinCodeSet ? () => bloc.add(const PinCodeDelete()) : null,
      onBackUp: onBackUp,
    );
  }
}

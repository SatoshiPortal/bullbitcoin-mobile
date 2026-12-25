import 'package:settings_pages/settings_pages.dart'
    show showErrorReportingConsent;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:settings/src/l10n.dart';
import 'package:settings/src/presentation/bloc/settings_cubit.dart';
import 'package:settings/src/widgets/settings_restart_dialog.dart';

abstract final class ErrorReportingConfirmationBottomSheet {
  static Future<void> show(BuildContext context) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    final settings = context.read<SettingsCubit>();
    final loc = context.loc;
    final accepted = await showErrorReportingConsent(
      context,
      title: loc.errorReportingProgramTitle,
      paragraphs: [
        (text: loc.errorReportingProgramDescriptionP1, emphasized: false),
        (text: loc.errorReportingProgramDescriptionP2, emphasized: true),
        (text: loc.errorReportingProgramDescriptionP3, emphasized: false),
        (text: loc.errorReportingProgramDescriptionP4, emphasized: false),
        (text: loc.errorReportingProgramDescriptionP5, emphasized: true),
      ],
      cancelLabel: loc.errorReportingCancelButton,
      acceptLabel: loc.errorReportingAcceptButton,
    );
    if (accepted != true) return;
    final saved = await settings.toggleErrorReporting(true);
    if (!saved || !navigator.mounted) return;
    await showSettingsRestartDialog(
      navigator.context,
      message: loc.errorReportingRestartSnackbar,
    );
  }
}

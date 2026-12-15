import 'package:bull_ui/bull_ui.dart' show BullSettingsEntryItem, BullSwitch;
import 'package:settings/src/l10n.dart';
import 'package:settings/src/presentation/bloc/settings_cubit.dart';
import 'package:settings/src/widgets/error_reporting_confirmation_bottom_sheet.dart';
import 'package:settings/src/widgets/settings_restart_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// The error reporting consent row, shared by the wizard and the settings.
class ErrorReportingConsentTile extends StatelessWidget {
  const ErrorReportingConsentTile({
    super.key,
    required this.value,
    required this.onChanged,
    this.title,
    this.subtitle,
    this.contentPadding = EdgeInsets.zero,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;

  /// Overrides the settings copy (the wizard presents its own wording).
  final String? title;
  final String? subtitle;
  final EdgeInsetsGeometry? contentPadding;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: BullSettingsEntryItem(
      icon: Icons.bug_report_outlined,
      contentPadding: contentPadding,
      title: title ?? context.loc.errorReportingConsentTitle,
      subtitle: subtitle ?? context.loc.errorReportingConsentDescription,
      trailing: BullSwitch(value: value, onChanged: onChanged),
    ),
  );
}

/// The saved error reporting choice: turning it on asks for confirmation,
/// turning it off takes effect after a restart.
class ErrorReportingSetting extends StatelessWidget {
  const ErrorReportingSetting({super.key, this.contentPadding});

  final EdgeInsetsGeometry? contentPadding;

  @override
  Widget build(BuildContext context) {
    final isEnabled = context
        .watch<SettingsCubit>()
        .state
        .isErrorReportingEnabled;

    return ErrorReportingConsentTile(
      value: isEnabled,
      contentPadding: contentPadding,
      onChanged: (value) async {
        if (value) {
          await ErrorReportingConfirmationBottomSheet.show(context);
        } else {
          final navigator = Navigator.of(context, rootNavigator: true);
          final message = context.loc.errorReportingRestartSnackbar;
          final saved = await context
              .read<SettingsCubit>()
              .toggleErrorReporting(false);
          if (!saved || !navigator.mounted) return;
          await showSettingsRestartDialog(navigator.context, message: message);
        }
      },
    );
  }
}

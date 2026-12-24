import 'dart:io' show exit;

import 'package:settings_pages/settings_pages.dart'
    show showRestartRequiredDialog;
import 'package:material_ui/material_ui.dart';
import 'package:settings/src/l10n.dart';

Future<void> showSettingsRestartDialog(
  BuildContext context, {
  required String message,
  VoidCallback? onClose,
}) {
  return showRestartRequiredDialog(
    context,
    title: context.loc.networkRestartDialogTitle,
    message: message,
    closeLabel: context.loc.networkRestartDialogAction,
    onClose: onClose ?? () => exit(0),
  );
}

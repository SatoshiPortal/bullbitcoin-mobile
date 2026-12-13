import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/l10n/apocalypse_localizations.dart';
import 'apocalypse_warning_overlay.dart';

/// Shows the bottom sheet explaining that sending is off during apocalypse mode.
Future<void> showSendingOffSheet(
  BuildContext context, {
  VoidCallback? onMigrate,
}) {
  final loc = ApocalypseLocalizations.of(context);
  return BullBottomSheet.show<void>(
    context: context,
    child: Builder(
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ApocalypseSheetContent(
            title: loc.apocalypseSendingOffSheetTitle,
            paragraphs: [(16.0, loc.apocalypseSendingOffSheetBody)],
            actions: [
              if (onMigrate case final migrate?) ...[
                BullButton.primary(
                  label: loc.apocalypseWarningMigrateButton,
                  onPressed: () {
                    Navigator.of(sheetContext).pop();
                    migrate();
                  },
                ),
                const Gap(12),
              ],
              BullButton.secondary(
                label: loc.apocalypseSendingOffSheetOk,
                onPressed: () => Navigator.of(sheetContext).pop(),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

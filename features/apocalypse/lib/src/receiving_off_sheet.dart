import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/l10n/apocalypse_localizations.dart';
import 'apocalypse_warning_overlay.dart';

/// Shows the bottom sheet explaining that receiving to other wallets is off
/// during apocalypse mode.
Future<void> showReceivingOffSheet(
  BuildContext context, {
  VoidCallback? onReceivePostApocalypse,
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
            title: loc.apocalypseReceivingOffSheetTitle,
            paragraphs: [(16.0, loc.apocalypseReceivingOffSheetBody)],
            actions: [
              if (onReceivePostApocalypse case final receive?) ...[
                BullButton.primary(
                  label: loc.apocalypseReceivingOffSheetButton,
                  onPressed: () {
                    Navigator.of(sheetContext).pop();
                    receive();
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

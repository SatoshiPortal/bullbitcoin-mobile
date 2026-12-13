import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'post_apocalypse_l10n.dart';

/// Asks whether to turn on Data backup for lower post-quantum fees.
Future<bool> showDataBackupSheet(BuildContext context) async {
  final l = context.paLoc;
  final result = await BullBottomSheet.show<bool>(
    context: context,
    child: Builder(
      builder: (sheetContext) {
        final colors = sheetContext.bull;
        final type = sheetContext.bullType;
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Semantics(
                          header: true,
                          namesRoute: true,
                          child: BullText(
                            l.dataBackupSheetTitle,
                            style: type.subtitle.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                            color: colors.onSurface,
                          ),
                        ),
                        const Gap(16),
                        BullText(
                          l.dataBackupSheetBody,
                          style: type.body,
                          color: colors.onSurface,
                        ),
                      ],
                    ),
                  ),
                ),
                const Gap(24),
                BullButton.primary(
                  label: l.dataBackupSheetConfirm,
                  onPressed: () => Navigator.of(sheetContext).pop(true),
                ),
                const Gap(12),
                BullButton.secondary(
                  label: l.dataBackupSheetDismiss,
                  onPressed: () => Navigator.of(sheetContext).pop(false),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
  return result ?? false;
}

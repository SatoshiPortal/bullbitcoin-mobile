import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/l10n/backups_localizations.dart';

/// The sheet that explains how to choose between the two backup options.
class BackupHelpSheet extends StatelessWidget {
  const BackupHelpSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final copy = BackupsLocalizations.of(context);
    return FractionallySizedBox(
      heightFactor: 0.75,
      child: BullSheetContent(
        title: copy.backupWalletHowToDecideBackupModalTitle,
        close: BullSheetCloseAction(
          tooltip: copy.closeDialogButton,
          onPressed: () => Navigator.pop(context),
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            BullText(
              copy.backupWalletHowToDecideBackupLosePhysical,
              style: context.bullType.label.copyWith(height: 1.5),
              maxLines: 8,
            ),
            const Gap(32),
            BullText(
              copy.backupWalletHowToDecideBackupEncryptedVault,
              style: context.bullType.label.copyWith(height: 1.5),
              maxLines: 16,
            ),
            const Gap(12),
            RichText(
              text: TextSpan(
                style: context.bullType.body,
                children: [
                  TextSpan(
                    text: copy
                        .backupWalletHowToDecideBackupPhysicalRecommendation,
                    style: context.bullType.caption.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  TextSpan(
                    text: copy
                        .backupWalletHowToDecideBackupPhysicalRecommendationText,
                    style: context.bullType.caption,
                  ),
                ],
              ),
            ),
            const Gap(12),
            RichText(
              text: TextSpan(
                style: context.bullType.body,
                children: [
                  TextSpan(
                    text: copy
                        .backupWalletHowToDecideBackupEncryptedRecommendation,
                    style: context.bullType.caption.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  TextSpan(
                    text: copy
                        .backupWalletHowToDecideBackupEncryptedRecommendationText,
                    style: context.bullType.caption,
                  ),
                ],
              ),
            ),
            const Gap(12),
            BullText(
              copy.backupWalletHowToDecideBackupMoreInfo,
              style: context.bullType.label.copyWith(height: 1.5),
            ),
            const Gap(20),
          ],
        ),
      ),
    );
  }
}

import 'package:bull_pages/bull_pages.dart';
import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../backups_copy.dart';

/// The backup options route.
///
/// Maps the resolved [BackupsCopy] onto the presentational [BackupOptionsView]
/// and keeps the destinations: the encrypted vault opens the recovery flow and
/// the physical backup is the host's callback.
class BackupOptionsScreen extends StatelessWidget {
  final BackupsCopy copy;
  final bool verify;
  final Widget encryptedIcon;
  final Widget physicalIcon;
  final void Function(BuildContext) onOpenPhysical;

  const BackupOptionsScreen({
    super.key,
    required this.copy,
    required this.verify,
    required this.encryptedIcon,
    required this.physicalIcon,
    required this.onOpenPhysical,
  });

  @override
  Widget build(BuildContext context) {
    return BackupOptionsView(
      title: verify ? copy.testTitle : copy.backupTitle,
      importanceWarning: copy.importanceWarning,
      encrypted: BackupOptionData(
        title: copy.encrypted.title,
        description: copy.encrypted.description,
        tag: copy.encrypted.tag,
        icon: encryptedIcon,
        onTap: () => RecoverBullFeature.open(
          context,
          verify ? RecoverBullFlow.testVault : RecoverBullFlow.secureVault,
        ),
      ),
      physical: BackupOptionData(
        title: copy.physical.title,
        description: copy.physical.description,
        tag: copy.physical.tag,
        icon: physicalIcon,
        onTap: () => onOpenPhysical(context),
      ),
      helpLabel: copy.helpLabel,
      onBack: () => context.pop(),
      help: BackupHelpSheet(
        copy: BackupHelpCopy(
          title: copy.helpTitle,
          closeLabel: copy.closeLabel,
          losePhysical: copy.losePhysical,
          encryptedVault: copy.encryptedVault,
          physicalRecommendation: copy.physicalRecommendation,
          physicalRecommendationText: copy.physicalRecommendationText,
          encryptedRecommendation: copy.encryptedRecommendation,
          encryptedRecommendationText: copy.encryptedRecommendationText,
          moreInfo: copy.moreInfo,
        ),
      ),
    );
  }
}

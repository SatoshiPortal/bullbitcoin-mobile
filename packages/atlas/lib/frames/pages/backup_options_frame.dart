import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_pages/bull_pages.dart';
import 'package:material_ui/material_ui.dart';

/// The backup options screen (`backup-options`, route
/// `/settings/backup-settings/backup-options`), as a real frame.
///
/// Copy is the app's English text. The encrypted vault and the physical backup
/// open the manifest entries the app's own destinations live in, and the help
/// link opens the same sheet the app presents.
class BackupOptionsFrame extends StatelessWidget {
  const BackupOptionsFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => BackupOptionsView(
      title: 'Backup your wallet',
      importanceWarning:
          'Without a backup, you will eventually lose access to your money. '
          'It is critically important to do a backup.',
      encrypted: BackupOptionData(
        title: 'Encrypted vault',
        description:
            'Anonymous backup with strong encryption using your cloud.',
        tag: 'Easy and simple (1 minute)',
        icon: const Icon(Icons.lock_outline),
        onTap: () => AtlasLink.open(context, 'backup-recoverbull'),
      ),
      physical: BackupOptionData(
        title: 'Physical backup',
        description:
            'Write down 12 words on a piece of paper. Keep them safe and make '
            'sure not to lose them.',
        tag: 'Trustless (take your time)',
        icon: const Icon(Icons.description_outlined),
        onTap: () => AtlasLink.open(context, 'start-physical-recovery'),
      ),
      helpLabel: 'How to decide?',
      onBack: () => AtlasLink.back(context),
      help: const BackupHelpSheet(
        copy: BackupHelpCopy(
          title: 'How to decide',
          closeLabel: 'Close',
          losePhysical:
              'One of the most common ways people lose their Bitcoin is '
              'because they lose the physical backup. Anybody that finds your '
              'physical backup will be able to take all your Bitcoin. If you '
              'are very confident that you can hide it well and never lose it, '
              "it's a good option.",
          encryptedVault:
              'The encrypted vault prevents you from thieves looking to steal '
              'your backup. It also prevents you from accidentally losing your '
              'backup since it will be stored in your cloud. Cloud storage '
              "providers like Google or Apple won't have access to your Bitcoin "
              'because the encryption password is too strong.',
          physicalRecommendation: 'Physical backup: ',
          physicalRecommendationText:
              'the trustless option, with nothing between you and your money.',
          encryptedRecommendation: 'Encrypted vault: ',
          encryptedRecommendationText:
              'the simple option, with strong encryption on top.',
          moreInfo: 'Read the documentation for the full comparison.',
        ),
      ),
    ),
  );
}

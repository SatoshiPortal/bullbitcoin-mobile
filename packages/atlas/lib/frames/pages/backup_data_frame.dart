import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:backup_metadata_pages/backup_metadata_pages.dart'
    show BackupMetadataIntroData, BackupMetadataIntroPage;
import 'package:material_ui/material_ui.dart';

class BackupDataFrame extends StatelessWidget {
  const BackupDataFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => BackupMetadataIntroPage(
      data: const BackupMetadataIntroData(
        title: 'Metadata backup',
        offTitle: 'Off',
        whatIsSaved: 'What is saved',
        labels: 'Labels',
        labelsDescription: 'Notes on transactions, addresses and coins, and which coins are frozen',
        walletNames: 'Wallet names',
        derivedAccounts: 'Derived accounts',
        neverSaved: 'Never saved',
        recoveryPhrase: 'Recovery phrase',
        keepPhysicalBackup: 'Keep your physical backup.',
        whoCanRead: 'Who can read it',
        privacy: "The backup is encrypted on this phone. Only your wallet's seed can open it: its recovery phrase, plus its passphrase if it has one. Watch-only wallets are not backed up.",
        createLabel: 'Create a backup',
        restoreLabel: 'Restore a backup',
      ),
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'backup-settings'),
      // The authorisation and restore steps remain in the app.
      onCreate: () {},
      onRestore: () {},
    ),
  );
}

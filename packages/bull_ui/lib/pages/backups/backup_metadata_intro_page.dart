import 'package:bull_ui/bull_ui.dart';

final class BackupMetadataIntroData {
  const BackupMetadataIntroData({
    required this.title,
    required this.offTitle,
    required this.whatIsSaved,
    required this.labels,
    required this.labelsDescription,
    required this.walletNames,
    required this.derivedAccounts,
    required this.neverSaved,
    required this.recoveryPhrase,
    required this.keepPhysicalBackup,
    required this.whoCanRead,
    required this.privacy,
    required this.createLabel,
    required this.restoreLabel,
  });

  final String title;

  /// The status heading of the page: the backup is off.
  final String offTitle;
  final String whatIsSaved;
  final String labels;
  final String labelsDescription;
  final String walletNames;
  final String derivedAccounts;
  final String neverSaved;
  final String recoveryPhrase;
  final String keepPhysicalBackup;
  final String whoCanRead;
  final String privacy;
  final String createLabel;
  final String restoreLabel;
}

/// The metadata backup entry when no backup location has been configured.
class BackupMetadataIntroPage extends StatelessWidget {
  const BackupMetadataIntroPage({
    super.key,
    required this.data,
    required this.onBack,
    required this.onCreate,
    required this.onRestore,
  });

  final BackupMetadataIntroData data;
  final VoidCallback onBack;
  final VoidCallback onCreate;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) => BullPageShell(
    title: data.title,
    onBack: onBack,
    footerActions: [
      BullButton.primary(
        label: data.createLabel,
        uppercase: true,
        onPressed: onCreate,
      ),
      BullButton.secondary(
        label: data.restoreLabel,
        uppercase: true,
        onPressed: onRestore,
      ),
    ],
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Gap(BullSpacing.sm),
        Semantics(
          header: true,
          label: data.offTitle,
          excludeSemantics: true,
          child: Text(
            data.offTitle.toUpperCase(),
            style: context.bullType.pageTitle.copyWith(
              color: context.bull.text,
            ),
          ),
        ),
        BullSectionHeader(title: data.whatIsSaved),
        BullListGroup(
          children: [
            BullListRow(
              icon: BullIcons.sell,
              title: data.labels,
              subtitle: data.labelsDescription,
            ),
            BullListRow(
              icon: BullIcons.accountBalanceWallet,
              title: data.walletNames,
            ),
            BullListRow(
              icon: BullIcons.accountTree,
              title: data.derivedAccounts,
            ),
          ],
        ),
        BullSectionHeader(title: data.neverSaved),
        BullListRow(
          icon: BullIcons.lockOpen,
          title: data.recoveryPhrase,
          subtitle: data.keepPhysicalBackup,
        ),
        BullSectionHeader(title: data.whoCanRead),
        Text(data.privacy, style: context.bullType.body),
      ],
    ),
  );
}

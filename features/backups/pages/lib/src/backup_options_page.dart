import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/l10n/backups_localizations.dart';

import 'backup_help_sheet.dart';

/// One backup option of [BackupOptionsPage].
final class _BackupOptionData {
  const _BackupOptionData({
    required this.title,
    required this.description,
    required this.onTap,
    this.tag,
  });

  /// The option title.
  final String title;

  /// The supporting line under the title.
  final String description;

  /// What choosing this option does.
  final VoidCallback onTap;

  /// An optional short tag, such as a recommendation.
  final String? tag;
}

/// The backup options screen as a pure page.
///
/// The feature and Atlas supply the destinations. Localized option and help
/// copy come from the same catalog in both environments.
class BackupOptionsPage extends StatelessWidget {
  const BackupOptionsPage({
    super.key,
    this.verify = false,
    required this.onBack,
    required this.onEncrypted,
    required this.onPhysical,
  });

  final bool verify;
  final VoidCallback onEncrypted;
  final VoidCallback onPhysical;

  /// Pops the route.
  final VoidCallback onBack;

  _BackupOptionData _encryptedOption(BackupsLocalizations loc) =>
      _BackupOptionData(
        title: loc.backupWalletEncryptedVaultTitle,
        description: loc.backupWalletEncryptedVaultDescription,
        tag: loc.backupWalletEncryptedVaultTag,
        onTap: onEncrypted,
      );

  _BackupOptionData _physicalOption(BackupsLocalizations loc) =>
      _BackupOptionData(
        title: loc.backupWalletPhysicalBackupTitle,
        description: loc.backupWalletPhysicalBackupDescription,
        tag: loc.backupWalletPhysicalBackupTag,
        onTap: onPhysical,
      );

  @override
  Widget build(BuildContext context) {
    final loc = BackupsLocalizations.of(context);
    final title = verify ? loc.testBackupTitle : loc.backupWalletTitle;
    final colors = context.bull;
    return BullScaffold(
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(BullSizes.topBar),
        child: BullTopBar(onBack: onBack, title: title),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: BullSpacing.page),
          children: [
            const Gap(BullSpacing.sm),
            BullText(
              loc.backupWalletImportanceWarning,
              style: context.bullType.body.copyWith(color: colors.textMuted),
              maxLines: 5,
            ),
            const Gap(BullSpacing.lg),
            BullListGroup(
              children: [
                _OptionListRow(option: _encryptedOption(loc)),
                _OptionListRow(option: _physicalOption(loc)),
              ],
            ),
            const Gap(BullSpacing.md),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: BullTextLink(
                text: loc.backupWalletHowToDecide,
                bold: true,
                onTap: () => BullBottomSheet.show(
                  context: context,
                  child: const BackupHelpSheet(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OptionListRow extends StatelessWidget {
  const _OptionListRow({required this.option});

  final _BackupOptionData option;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return Semantics(
      button: true,
      label: [option.title, option.description, ?option.tag].join('\n'),
      excludeSemantics: true,
      onTap: option.onTap,
      child: BullListRow(
        title: option.title,
        subtitle: option.description,
        trailing: switch (option.tag) {
          final tag? => BullBadge(
            label: tag,
            background: colors.successContainer,
            foreground: colors.success,
            uppercase: true,
          ),
          null => null,
        },
        showChevron: true,
        onTap: option.onTap,
      ),
    );
  }
}

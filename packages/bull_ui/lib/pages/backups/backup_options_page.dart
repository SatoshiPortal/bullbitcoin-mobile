import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

/// One backup option of [BackupOptionsPage].
final class BackupOptionData {
  const BackupOptionData({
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
/// The owning feature resolves the copy and the destinations: the
/// encrypted vault and the physical backup each arrive as a
/// [BackupOptionData], and [help] is the sheet opened by [helpLabel]. Nothing
/// here reads a recovery flow or a bloc, so the same widget renders in the app
/// and in the dev atlas.
class BackupOptionsPage extends StatelessWidget {
  const BackupOptionsPage({
    super.key,
    required this.title,
    required this.importanceWarning,
    required this.encrypted,
    required this.physical,
    required this.helpLabel,
    required this.onBack,
    this.help,
  });

  /// Top-bar title.
  final String title;

  /// The warning above the options, already translated.
  final String importanceWarning;

  /// The encrypted-vault option.
  final BackupOptionData encrypted;

  /// The physical-backup option.
  final BackupOptionData physical;

  /// Label of the link that explains how to choose.
  final String helpLabel;

  /// Pops the route.
  final VoidCallback onBack;

  /// Content of the help sheet; the link is hidden when this is null.
  final Widget? help;

  @override
  Widget build(BuildContext context) {
    final help = this.help;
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
              importanceWarning,
              style: context.bullType.body.copyWith(color: colors.textMuted),
              maxLines: 5,
            ),
            const Gap(BullSpacing.lg),
            BullListGroup(
              children: [
                _OptionListRow(option: encrypted),
                _OptionListRow(option: physical),
              ],
            ),
            const Gap(BullSpacing.md),
            if (help != null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: BullTextLink(
                  text: helpLabel,
                  bold: true,
                  onTap: () =>
                      BullBottomSheet.show(context: context, child: help),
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

  final BackupOptionData option;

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

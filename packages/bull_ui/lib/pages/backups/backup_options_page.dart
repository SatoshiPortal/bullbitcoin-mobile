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
    return Scaffold(
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(onBack: onBack, title: title),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          children: [
            const Gap(20),
            BullText(
              importanceWarning,
              textAlign: TextAlign.center,
              style: context.bullType.body.copyWith(
                fontWeight: FontWeight.w500,
              ),
              maxLines: 5,
            ),
            const Gap(16),
            _OptionCard(
              option: encrypted,
              illustration: BullBrandAssets.encryptedVault,
            ),
            const Gap(16),
            _OptionCard(
              option: physical,
              illustration: BullBrandAssets.physicalBackup,
            ),
            const Gap(16),
            if (help != null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: () =>
                      BullBottomSheet.show(context: context, child: help),
                  child: BullText(
                    helpLabel,
                    style: context.bullType.subtitle
                        .copyWith(fontWeight: FontWeight.w700)
                        .copyWith(color: context.bull.primary),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A card as the single named button it is: the card already exposes its
/// title, description and tag, so the wrapper only adds the button role the
/// surrounding list needs.
class _OptionCard extends StatelessWidget {
  final BackupOptionData option;
  final AssetImage illustration;

  const _OptionCard({required this.option, required this.illustration});

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: BullBackupOptionCard(
          icon: Image(image: illustration, fit: BoxFit.contain),
          title: option.title,
          description: option.description,
          tag: option.tag,
          onTap: option.onTap,
        ),
      ),
    );
  }
}

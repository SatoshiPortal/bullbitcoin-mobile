import '../generated/l10n/import_localizations.dart' show ImportLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The "Add a wallet" choice (`i-add`): a recovery phrase, a hardware wallet
/// or a watch-only key, each a row that opens its own flow.
///
/// A null [onHardware] hides the hardware row, for networks without hardware
/// wallet support.
class ImportHomePage extends StatelessWidget {
  final VoidCallback onBack;
  final VoidCallback onRecoveryPhrase;
  final VoidCallback? onHardware;
  final VoidCallback onWatchOnly;

  const ImportHomePage({
    super.key,
    required this.onBack,
    required this.onRecoveryPhrase,
    required this.onHardware,
    required this.onWatchOnly,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ImportLocalizations.of(context);
    final title = loc.importWalletTitle;
    return BullPageShell(
      onBack: onBack,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Gap(BullSpacing.xs),
          // Shown uppercase, announced in its original casing.
          Semantics(
            header: true,
            label: title,
            child: ExcludeSemantics(
              child: Text(
                title.toUpperCase(),
                style: context.bullType.pageTitle.copyWith(
                  color: context.bull.text,
                ),
              ),
            ),
          ),
          const Gap(BullSpacing.lg),
          BullListGroup(
            children: [
              BullListRow(
                density: BullListRowDensity.tall,
                leading: const BullIconBox(icon: Icons.edit_outlined),
                title: loc.importWalletRecoveryPhrase,
                onTap: onRecoveryPhrase,
              ),
              if (onHardware case final onHardware?)
                BullListRow(
                  density: BullListRowDensity.tall,
                  leading: const BullIconBox(icon: Icons.smartphone_outlined),
                  title: loc.importWalletHardware,
                  onTap: onHardware,
                ),
              BullListRow(
                density: BullListRowDensity.tall,
                leading: const BullIconBox(icon: Icons.visibility_outlined),
                title: loc.importWalletWatchOnly,
                onTap: onWatchOnly,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

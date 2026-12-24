import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/l10n/onboarding_localizations.dart';

/// The recovery choice (`o-recover`) as a pure page: the encrypted vault
/// first, then the recovery phrase, each a row that opens its own flow.
class OnboardingRecoverOptionsPage extends StatelessWidget {
  const OnboardingRecoverOptionsPage({
    super.key,
    required this.onBack,
    required this.onEncryptedBackup,
    required this.onPhysicalBackup,
  });

  final VoidCallback onBack;
  final VoidCallback onEncryptedBackup;
  final VoidCallback onPhysicalBackup;

  @override
  Widget build(BuildContext context) {
    final loc = OnboardingLocalizations.of(context);
    final title = loc.onboardingRestoreYourWallet;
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
                leading: const BullIconBox(icon: Icons.lock_outline),
                title: loc.onboardingEncryptedVault,
                onTap: onEncryptedBackup,
              ),
              BullListRow(
                density: BullListRowDensity.tall,
                leading: const BullIconBox(icon: Icons.edit_outlined),
                title: loc.onboardingRecoveryPhrase,
                onTap: onPhysicalBackup,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The recovery choice (`o-recover`) as a pure page: the encrypted vault
/// first, then the recovery phrase, each a row that opens its own flow.
class OnboardingRecoverOptionsPage extends StatelessWidget {
  const OnboardingRecoverOptionsPage({
    super.key,
    required this.title,
    required this.encryptedBackupTitle,
    required this.physicalBackupTitle,
    required this.onBack,
    required this.onEncryptedBackup,
    required this.onPhysicalBackup,
  });

  final String title;
  final String encryptedBackupTitle;
  final String physicalBackupTitle;
  final VoidCallback onBack;
  final VoidCallback onEncryptedBackup;
  final VoidCallback onPhysicalBackup;

  @override
  Widget build(BuildContext context) => BullPageShell(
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
              title: encryptedBackupTitle,
              onTap: onEncryptedBackup,
            ),
            BullListRow(
              density: BullListRowDensity.tall,
              leading: const BullIconBox(icon: Icons.edit_outlined),
              title: physicalBackupTitle,
              onTap: onPhysicalBackup,
            ),
          ],
        ),
      ],
    ),
  );
}

import 'package:backups/src/backups_l10n.dart';
import 'package:bull_ui/bull_ui.dart';

class BackupTestSuccessView extends StatelessWidget {
  const BackupTestSuccessView({super.key, required this.onContinue});

  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    return BullScaffold(
      // The scene is always drawn on its own dark background.
      backgroundColor: PaymentAnimationPalette.standard.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(BullSpacing.page),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  child: BullTestedPhrase(
                    status: loc.testBackupSuccessTitle,
                    description: loc.testBackupSuccessMessage,
                  ),
                ),
              ),
              const Gap(BullSpacing.md),
              BullButton.primary(
                label: loc.testBackupSuccessButton,
                onPressed: onContinue,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

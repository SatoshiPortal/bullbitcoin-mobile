import 'package:backups_pages/backups_pages.dart' show BackupOptionsPage;
import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The backup options route.
///
/// Keeps the destinations: the encrypted vault opens the recovery flow and
/// the physical backup is the host's callback.
class BackupOptionsView extends StatelessWidget {
  final bool verify;
  final void Function(BuildContext) onOpenPhysical;

  const BackupOptionsView({
    super.key,
    required this.verify,
    required this.onOpenPhysical,
  });

  @override
  Widget build(BuildContext context) {
    void openEncrypted() => RecoverBullFeature.open(
      context,
      verify ? RecoverBullFlow.testVault : RecoverBullFlow.secureVault,
    );
    return BackupOptionsPage(
      verify: verify,
      onBack: () => context.pop(),
      onEncrypted: openEncrypted,
      onPhysical: () => onOpenPhysical(context),
    );
  }
}

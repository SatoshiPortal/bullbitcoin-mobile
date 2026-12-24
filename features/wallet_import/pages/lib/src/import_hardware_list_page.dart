import '../generated/l10n/import_localizations.dart' show ImportLocalizations;

import 'package:bull_ui/bull_ui.dart';

enum ImportHardwareListOption {
  coldcardQ,
  coldcardMk4,
  seedSigner,
  specter,
  krux,
  jade,
  passport,
  keystone,
  ledger,
  bitBox,
  bitBoxNova;

  String _label(ImportLocalizations loc) => switch (this) {
    coldcardQ => loc.importWalletColdcardQ,
    coldcardMk4 => loc.importWalletColdcardMk4,
    seedSigner => loc.importWalletSeedSigner,
    specter => loc.importWalletSpecter,
    krux => loc.importWalletKrux,
    jade => loc.importWalletJade,
    passport => loc.importWalletPassport,
    keystone => loc.importWalletKeystone,
    ledger => loc.importWalletLedger,
    bitBox => loc.importWalletBitBox,
    bitBoxNova => loc.importWalletBitBoxNova,
  };
}

typedef ImportHardwareDeviceData = ({
  ImportHardwareListOption device,
  VoidCallback onTap,
});

/// The hardware wallet list (`i-hw`): one sentence on what importing a
/// hardware wallet means, then a row per supported device.
class ImportHardwareListPage extends StatelessWidget {
  final List<ImportHardwareDeviceData> devices;
  final VoidCallback onBack;

  const ImportHardwareListPage({
    super.key,
    required this.devices,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ImportLocalizations.of(context);
    return BullPageShell(
      title: loc.importWalletHardware,
      onBack: onBack,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            loc.importHardwareDescription,
            style: context.bullType.body.copyWith(
              color: context.bull.textMuted,
            ),
          ),
          const Gap(BullSpacing.md),
          BullListGroup(
            children: [
              for (final entry in devices)
                BullListRow(
                  density: BullListRowDensity.compact,
                  title: entry.device._label(loc),
                  onTap: entry.onTap,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

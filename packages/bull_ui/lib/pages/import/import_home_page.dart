import 'package:bull_ui/bull_ui.dart'
    show
        BullTabMenuVerticalButton,
        BullText,
        BullTypographyX,
        BullUiLocalizations,
        Gap;
import 'package:material_ui/material_ui.dart';

enum ImportHomeOption {
  mnemonic,
  watchOnly,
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

  String _label(BullUiLocalizations loc) => switch (this) {
    mnemonic => loc.importWalletImportMnemonic,
    watchOnly => loc.importWalletImportWatchOnly,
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

typedef ImportHomeActionData = ({ImportHomeOption option, VoidCallback onTap});

class ImportHomePage extends StatelessWidget {
  final List<ImportHomeActionData> genericActions;
  final List<ImportHomeActionData> hardwareActions;

  const ImportHomePage({
    super.key,
    required this.genericActions,
    required this.hardwareActions,
  });

  @override
  Widget build(BuildContext context) {
    final loc = BullUiLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(loc.importWalletTitle)),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: .stretch,
            children: [
              const Gap(16),
              ..._section(
                context,
                loc.importWalletSectionGeneric,
                genericActions,
              ),
              if (hardwareActions.isNotEmpty)
                Column(
                  crossAxisAlignment: .stretch,
                  children: [
                    const Gap(24),
                    ..._section(
                      context,
                      loc.importWalletSectionHardware,
                      hardwareActions,
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _section(
    BuildContext context,
    String title,
    List<ImportHomeActionData> actions,
  ) => [
    Semantics(
      header: true,
      child: BullText(
        title,
        style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
      ),
    ),
    const Gap(12),
    for (final (index, action) in actions.indexed) ...[
      if (index != 0) const Gap(16),
      BullTabMenuVerticalButton(
        title: action.option._label(BullUiLocalizations.of(context)),
        onTap: action.onTap,
      ),
    ],
  ];
}

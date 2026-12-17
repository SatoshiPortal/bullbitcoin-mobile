import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/sp_fixture.dart';
import 'package:bull_ui/pages.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class SpSetupFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SpSetupFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) =>
      AtlasNavigableFrame(entry: entry, builder: _setup);
}

Widget _setup(BuildContext context) {
  final blindbit = SpDemoBackend('Blindbit URL', spDemoBlindbit);
  final electrum = SpDemoBackend('Electrum URL', spDemoElectrum);
  var history = 0;
  return StatefulBuilder(
    builder: (context, setState) => SpSetupPage(
      title: 'Create Silent Payments Wallet',
      isBusy: false,
      form: SpBackendFormSection(
        networkField: const SpSetupNetwork(
          label: 'Network',
          network: 'mainnet',
        ),
        blindbit: blindbit.field(setState),
        electrum: electrum.field(setState),
        testLabel: 'Test',
        isBusy: false,
        extraFields: SpScanStartOptions(
          label: 'Wallet history',
          selected: history,
          onChanged: (index) => setState(() => history = index),
          options: const [
            (
              title: 'New wallet',
              subtitle:
                  'Starts watching from the current block. No scan needed.',
            ),
            (
              title: 'Import existing wallet',
              subtitle: 'Choose where scanning starts on the next screen.',
            ),
          ],
        ),
        submit: SpBackendSubmit(
          label: 'Create',
          // Demonstrate the successful destination without creating a wallet.
          onPressed: blindbit.connected && electrum.connected
              ? () {
                  final router = GoRouter.of(context);
                  AtlasWalletScope.of(context).silentHasScanned = history == 0;
                  if (history == 0) {
                    router.go(AtlasLink.locationOf('home-wallet'));
                  } else {
                    router.go(AtlasLink.locationOf('tools-sp-wallet-detail'));
                    router.push<void>(AtlasLink.locationOf('tools-sp-scan'));
                  }
                }
              : null,
        ),
      ),
    ),
  );
}

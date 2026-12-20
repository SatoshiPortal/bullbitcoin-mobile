import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/sp_fixture.dart';
import 'package:bull_ui/bull_ui.dart' show BullBottomSheet;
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
  final blindbit = SpDemoBackend('Blindbit', spDemoBlindbit);
  final electrum = SpDemoBackend('Electrum', spDemoElectrum);
  var history = 0;
  return StatefulBuilder(
    builder: (context, setState) => SpSetupPage(
      title: 'Silent Payments',
      headline: 'New Silent Payments wallet',
      isBusy: false,
      scanStart: SpScanStartOptions(
        label: 'Wallet history',
        selected: history,
        onChanged: (index) => setState(() => history = index),
        options: const [
          (
            title: 'New wallet',
            subtitle: 'Starts watching from the current block. No scan needed.',
          ),
          (
            title: 'Import existing wallet',
            subtitle: 'Choose where scanning starts on the next screen.',
          ),
        ],
      ),
      serversLabel: 'Server',
      servers: SpServerRows(
        servers: [blindbit.row, electrum.row],
        editLabel: 'Edit servers',
        onTap: () => _openServers(context, blindbit, electrum, setState),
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
  );
}

Future<void> _openServers(
  BuildContext context,
  SpDemoBackend blindbit,
  SpDemoBackend electrum,
  StateSetter updatePage,
) => BullBottomSheet.show<void>(
  context: context,
  avoidKeyboard: true,
  child: StatefulBuilder(
    builder: (sheetContext, setState) {
      void update(void Function() change) {
        setState(change);
        updatePage(() {});
      }

      return SpServerSheet(
        title: 'Server settings',
        child: SpBackendFormSection(
          networkField: const SpSetupNetwork(
            label: 'Network',
            network: 'mainnet',
          ),
          blindbit: blindbit.field(update),
          electrum: electrum.field(update),
          testLabel: 'Test',
          isBusy: false,
          submit: SpBackendSubmit(
            label: 'Done',
            onPressed: () => Navigator.of(sheetContext).pop(),
          ),
        ),
      );
    },
  ),
);

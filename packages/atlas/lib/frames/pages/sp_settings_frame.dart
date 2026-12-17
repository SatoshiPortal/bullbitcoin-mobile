import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/sp_fixture.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class SpSettingsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SpSettingsFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) =>
      AtlasNavigableFrame(entry: entry, builder: _settings);
}

Widget _settings(BuildContext context) {
  final blindbit = SpDemoBackend('Blindbit URL', spDemoBlindbit);
  final electrum = SpDemoBackend('Electrum URL', spDemoElectrum);
  var showConsole = true;
  return StatefulBuilder(
    builder: (context, setState) {
      final demo = AtlasWalletScope.of(context);
      return SpSettingsPage(
        copy: const (
          title: 'Silent Payments Wallet Settings',
          backendTitle: 'Server settings',
          walletTitle: 'Wallet management',
          consoleTitle: 'Notifications (debug)',
          consoleEmpty: 'No notifications yet.',
          clearConsole: 'Clear',
        ),
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
        backendForm: SpBackendFormSection(
          networkField: const SpSettingsNetwork(
            network: 'mainnet',
            label: 'Network',
            helperText: 'Network is fixed after wallet creation',
          ),
          blindbit: blindbit.field(setState),
          electrum: electrum.field(setState),
          testLabel: 'Test',
          isBusy: false,
          submit: SpBackendSubmit(
            label: 'Save server settings',
            onPressed: blindbit.connected && electrum.connected ? () {} : null,
          ),
        ),
        walletEntries: [
          _entry(
            context,
            Icons.account_balance_wallet,
            'Open wallet',
            'tools-sp-wallet-detail',
          ),
          _entry(context, Icons.toll, 'Coins', 'tools-sp-coins'),
          _entry(context, Icons.search, 'Scan', 'tools-sp-scan'),
          _entry(
            context,
            Icons.verified_outlined,
            'Header validation',
            'tools-sp-header-validation',
          ),
          SpAutoScanEntry(
            title: 'Automatic scanning',
            subtitle: demo.silentAutoScan
                ? 'On, new blocks are scanned as they arrive'
                : 'Off, you start every scan',
            enabled: demo.silentAutoScan,
            onChanged: (value) => demo.silentAutoScan = value,
          ),
          SpSettingsEntry(
            icon: Icons.filter_alt_outlined,
            title: 'Minimum scan amount',
            subtitle: '500 sats',
            onTap: () {},
          ),
          SpSettingsEntry(
            icon: Icons.restart_alt,
            title: 'Clear scan state',
            onTap: () {},
          ),
          SpSettingsEntry(
            icon: Icons.delete_outline,
            title: 'Delete Silent Payments wallet',
            destructive: true,
            onTap: () {},
          ),
        ],
        consoleLines: showConsole
            ? const [
                '10:08:02  ScanStarted ${spDemoLastScanned + 1} -> $spDemoTip',
              ]
            : const [],
        onClearConsole: showConsole
            ? () => setState(() => showConsole = false)
            : null,
      );
    },
  );
}

Widget _entry(BuildContext context, IconData icon, String title, String id) =>
    SpSettingsEntry(
      icon: icon,
      title: title,
      onTap: () => AtlasLink.open(context, id),
    );

import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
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
  var blindbit = spDemoBlindbit;
  var electrum = spDemoElectrum;
  var autoScan = true;
  var showConsole = true;
  return StatefulBuilder(
    builder: (context, setState) => SpSettingsPage(
      copy: const (
        title: 'Silent Payments Wallet Settings',
        backendTitle: 'Server settings',
        walletTitle: 'Wallet management',
        consoleTitle: 'Notifications (debug)',
        consoleEmpty: 'No notifications yet.',
        clearConsole: 'Clear',
      ),
      onBack: () =>
          AtlasLink.back(context, fallbackEntryId: 'tools-sp-wallet-detail'),
      backendForm: SpBackendFormSection(
        networkField: TextFormField(
          initialValue: 'mainnet',
          enabled: false,
          decoration: const InputDecoration(
            labelText: 'Network',
            helperText: 'Network is fixed after wallet creation',
          ),
        ),
        blindbit: spDemoBackend(
          label: 'Blindbit URL',
          value: blindbit,
          onChanged: (value) => setState(() => blindbit = value),
        ),
        electrum: spDemoBackend(
          label: 'Electrum URL',
          value: electrum,
          onChanged: (value) => setState(() => electrum = value),
        ),
        testLabel: 'Test',
        isBusy: false,
        submit: SpBackendSubmit(
          label: 'Save server settings',
          onPressed: () {},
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
          subtitle: autoScan
              ? 'On, new blocks are scanned as they arrive'
              : 'Off, you start every scan',
          enabled: autoScan,
          onChanged: (value) => setState(() => autoScan = value),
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
          ? const ['10:08:02  ScanStarted 899000 -> 900001']
          : const [],
      onClearConsole: showConsole
          ? () => setState(() => showConsole = false)
          : null,
    ),
  );
}

Widget _entry(BuildContext context, IconData icon, String title, String id) =>
    SpSettingsEntry(
      icon: icon,
      title: title,
      onTap: () => AtlasLink.open(context, id),
    );

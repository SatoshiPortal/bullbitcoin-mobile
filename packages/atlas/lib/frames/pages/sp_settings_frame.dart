import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/sp_fixture.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class SpSettingsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SpSettingsFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => const _SpSettingsFixture(),
  );
}

class _SpSettingsFixture extends StatefulWidget {
  const _SpSettingsFixture();

  @override
  State<_SpSettingsFixture> createState() => _SpSettingsFixtureState();
}

class _SpSettingsFixtureState extends State<_SpSettingsFixture> {
  var _blindbit = 'https://blindbit.example.invalid';
  var _electrum = 'ssl://electrum.example.invalid:50002';
  var _autoScan = true;
  var _showConsole = true;

  @override
  Widget build(BuildContext context) => SpSettingsPage(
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
        value: _blindbit,
        onChanged: (value) => setState(() => _blindbit = value),
      ),
      electrum: spDemoBackend(
        label: 'Electrum URL',
        value: _electrum,
        onChanged: (value) => setState(() => _electrum = value),
      ),
      testLabel: 'Test',
      isBusy: false,
      submit: BullButton.primary(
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
      BullSettingsEntryItem(
        icon: Icons.autorenew,
        title: 'Automatic scanning',
        subtitle: _autoScan
            ? 'On, new blocks are scanned as they arrive'
            : 'Off, you start every scan',
        trailing: Switch(
          value: _autoScan,
          onChanged: (value) => setState(() => _autoScan = value),
        ),
      ),
      BullSettingsEntryItem(
        icon: Icons.filter_alt_outlined,
        title: 'Minimum scan amount',
        subtitle: '500 sats',
        onTap: () {},
      ),
      BullSettingsEntryItem(
        icon: Icons.restart_alt,
        title: 'Clear scan state',
        onTap: () {},
      ),
      BullSettingsEntryItem(
        icon: Icons.delete_outline,
        title: 'Delete Silent Payments wallet',
        iconColor: context.bull.error,
        textColor: context.bull.error,
        onTap: () {},
      ),
    ],
    consoleLines: _showConsole
        ? const ['10:08:02  Header validation started']
        : const [],
    onClearConsole: _showConsole
        ? () => setState(() => _showConsole = false)
        : null,
  );

  Widget _entry(BuildContext context, IconData icon, String title, String id) =>
      BullSettingsEntryItem(
        icon: icon,
        title: title,
        onTap: () => AtlasLink.open(context, id),
      );
}

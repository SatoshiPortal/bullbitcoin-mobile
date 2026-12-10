import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/sp_fixture.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';

class SpSetupFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SpSetupFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => const _SpSetupFixture(),
  );
}

class _SpSetupFixture extends StatefulWidget {
  const _SpSetupFixture();

  @override
  State<_SpSetupFixture> createState() => _SpSetupFixtureState();
}

class _SpSetupFixtureState extends State<_SpSetupFixture> {
  var _blindbit = 'https://blindbit.example.invalid';
  var _electrum = 'ssl://electrum.example.invalid:50002';
  var _history = 0;

  @override
  Widget build(BuildContext context) => SpSetupPage(
    title: 'Create Silent Payments Wallet',
    isBusy: false,
    form: SpBackendFormSection(
      networkField: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Network', style: context.bullType.body),
          const Gap(4),
          const Text('mainnet'),
        ],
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
      extraFields: SpScanStartOptions(
        label: 'Wallet history',
        selected: _history,
        onChanged: (index) => setState(() => _history = index),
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
      submit: BullButton.primary(
        label: 'Create',
        // Demonstrate the successful destination without creating a wallet.
        onPressed: () => AtlasLink.open(
          context,
          _history == 0 ? 'home-wallet' : 'tools-sp-scan',
        ),
      ),
    ),
  );
}

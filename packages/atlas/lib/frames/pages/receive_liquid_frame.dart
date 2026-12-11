import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/receive_fixture.dart';
import 'package:bull_ui/bull_ui.dart';

class ReceiveLiquidFrame extends StatelessWidget {
  const ReceiveLiquidFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) =>
      AtlasNavigableFrame(entry: entry, builder: (_) => const _LiquidFixture());
}

class _LiquidFixture extends StatefulWidget {
  const _LiquidFixture();

  @override
  State<_LiquidFixture> createState() => _LiquidFixtureState();
}

class _LiquidFixtureState extends State<_LiquidFixture> {
  static const _address = 'lq1-demo-liquid-address-not-payable';
  final _amount = TextEditingController();

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ReceiveFixtureScaffold(
    selectedMethod: 'Liquid',
    backEntryId: 'home-wallet',
    child: ReceiveQrFixture(
      payload: _address,
      isLightning: false,
      caption: 'Instant Payments Wallet · lq1-demo…payable',
      amountInput: BullAmountInput(
        canonicalUnit: .sats,
        amountController: _amount,
        isLiquid: true,
        emptyEquivalent: 'Optional',
        framed: true,
      ),
      advancedSettings: const BullSettingsEntryTile(
        label: 'Advanced settings',
        summary: 'Instant Payments Wallet',
        onPressed: null,
      ),
    ),
  );
}

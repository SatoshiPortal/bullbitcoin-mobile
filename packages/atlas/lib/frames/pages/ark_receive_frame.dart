import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/ark_demo.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/receive_fixture.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class ArkReceiveFrame extends StatelessWidget {
  const ArkReceiveFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (_) => const ArkReceiveFixture(),
  );
}

class ArkReceiveFixture extends StatefulWidget {
  const ArkReceiveFixture({super.key});

  @override
  State<ArkReceiveFixture> createState() => _ArkReceiveFixtureState();
}

class _ArkReceiveFixtureState extends State<ArkReceiveFixture> {
  final _controller = TextEditingController();
  bool _lightning = false;
  int? _requested;
  String _amount = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final requested = _requested;
    final entered = int.tryParse(_amount);
    final invoice = _lightning && requested != null;
    final minimum = demoArkMinimumNet + demoArkLightningReceiveFee;
    return ArkReceivePage(
      data: ArkReceiveData(
        lightning: _lightning,
        loading: false,
        failure: null,
        destination: !_lightning
            ? demoArkAddress
            : invoice
            ? demoArkInvoice(requested)
            : null,
        destinationLabel: invoice ? 'Invoice' : 'Address',
        qrLabel: !_lightning
            ? 'Ark address'
            : invoice
            ? 'Lightning invoice'
            : 'Unknown',
      ),
      copy: const ArkReceiveCopy(
        receive: 'Receive',
        receiveTabArk: 'Ark',
        receiveTabLightning: 'Lightning',
        amountLabel: 'Amount',
        unavailable: 'Ark is unavailable. Try again.',
        generate: 'Create request',
      ),
      amountInput: _lightning && !invoice
          ? ArkReceiveAmountField(
              controller: _controller,
              readOnly: false,
              equivalent: entered == null ? '' : '~${demoArkFiat(entered)}',
              onAmountChanged: (text) => setState(() {
                _amount = text;
                _requested = null;
              }),
            )
          : null,
      facts: invoice
          ? ArkReviewFacts(
              children: [
                const ArkReviewFact(
                  label: 'Fee (sats)',
                  value: '$demoArkLightningReceiveFee',
                ),
                ArkReviewFact(
                  label: 'Net amount (sats)',
                  value: '${requested - demoArkLightningReceiveFee}',
                  detail:
                      '~${demoArkFiat(requested - demoArkLightningReceiveFee)}',
                ),
              ],
            )
          : null,
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'ark-account'),
      onSelect: (value) => setState(() {
        if (_lightning == value) return;
        _lightning = value;
        _requested = null;
      }),
      onCopy: (value) => copyReceiveFixture(context, value),
      onGenerate: entered == null || entered < minimum
          ? null
          : () => setState(() => _requested = entered),
    );
  }
}

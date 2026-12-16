import 'package:atlas/atlas_entry.dart';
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
  static const _address =
      'ark1pwh9vsmezqqpharv69q4z8m6x364d5m5prnmcalcalq9pdmzw0y7mpveck4pcfhezqypczkrrj3lkx5ue4qrf4jc7ztpt9htdttmh2judhqnu7aue8p0y9mqkr4cq';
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
    return ArkReceivePage(
      data: ArkReceiveData(
        lightning: _lightning,
        loading: false,
        failure: null,
        destination: !_lightning
            ? _address
            : invoice
            ? receiveInvoicePayload(requested).toLowerCase()
            : null,
        destinationLabel: invoice ? 'Invoice' : 'Address',
        qrLabel: !_lightning
            ? 'Ark address'
            : invoice
            ? 'Lightning invoice'
            : 'Unavailable',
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
              equivalent: entered == null
                  ? ''
                  : '~${receiveFixtureAmount(entered).fiat}',
              onAmountChanged: (text) => setState(() => _amount = text),
            )
          : null,
      facts: invoice
          ? const ArkReviewFacts(
              children: [
                ArkReviewFact(
                  label: 'Invoice expires',
                  value: '2026-12-16 12:15:00.000',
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
      onGenerate: entered == null || entered <= 0
          ? null
          : () => setState(() => _requested = entered),
    );
  }
}

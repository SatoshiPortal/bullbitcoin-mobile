import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class SpReceiveFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SpReceiveFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => const _SpReceiveFixture(),
  );
}

class _SpReceiveFixture extends StatefulWidget {
  const _SpReceiveFixture();

  @override
  State<_SpReceiveFixture> createState() => _SpReceiveFixtureState();
}

class _SpReceiveFixtureState extends State<_SpReceiveFixture> {
  int _demoAddress = 0;

  @override
  Widget build(BuildContext context) => SpReceivePage(
    copy: const (
      title: 'Receive',
      reusableTab: 'Silent Payment',
      taprootTab: 'Taproot',
      reusableStatus: 'Manual scan required',
      reusableInfo: 'This address is reusable. Incoming payments appear after they confirm and are scanned.',
      reusableUnavailable:
          'Reusable address unavailable. Pull to refresh or reopen the wallet.',
      taprootInfo: 'Standard Bitcoin address. Funds appear immediately on-chain. Generate a new one for each payment to avoid address reuse.',
      taprootEmpty: 'Tap below to generate a fresh taproot receive address.',
      generate: 'Generate address',
      generateNew: 'Generate new address',
      qrLabel: 'QR Code',
      addressTitle: 'Address',
      viewLabel: 'View address',
      copyLabel: 'Copy',
      copiedMessage: 'Copied to clipboard',
    ),
    // Deliberately not valid payment destinations.
    reusableAddress: 'sp1qdemo-atlas-not-a-real-address',
    taprootAddress: _demoAddress == 0
        ? ''
        : 'bc1pdemo-atlas-invalid-$_demoAddress',
    isLoading: false,
    onGenerate: () => setState(() => _demoAddress++),
    onBack: () =>
        AtlasLink.back(context, fallbackEntryId: 'tools-sp-wallet-detail'),
  );
}

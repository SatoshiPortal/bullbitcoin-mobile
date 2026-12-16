import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class SpReceiveFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SpReceiveFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    initialParentEntryId: 'tools-sp-wallet-detail',
    builder: (_) => const SpReceiveFixture(),
  );
}

class SpReceiveFixture extends StatefulWidget {
  const SpReceiveFixture({super.key});

  @override
  State<SpReceiveFixture> createState() => _SpReceiveFixtureState();
}

class _SpReceiveFixtureState extends State<SpReceiveFixture> {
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
    // Correctly shaped, with deliberately invalid checksums.
    reusableAddress: 'sp1qqdpels3srq45dlezqvk20t3dlueftry6p5thc7msjm0s6jm3g84jzq5rxzzunfck6d45va2jcqxk429agt3e4klf3vzmcgp3zqthryhhqgnz4k3q',
    taprootAddress: switch (_demoAddress) {
      0 => '',
      final n when n.isOdd =>
        'bc1p0e9sutev5p0whwkdqdzy6gw03m6g66zuullc4erh80u7qezneskq9pj5nq',
      _ => 'bc1p0e9sutev5p0whwkdqdzy6gw03m6g66zuullc4erh80u7qezneskq9pj5np',
    },
    isLoading: false,
    onGenerate: () => setState(() => _demoAddress++),
  );
}

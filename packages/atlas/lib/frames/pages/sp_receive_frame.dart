import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/sp_fixture.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class SpReceiveFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SpReceiveFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    initialParentEntryId: 'tools-sp-wallet-detail',
    builder: _receive,
  );
}

Widget _receive(BuildContext context) {
  var index = 0;
  return StatefulBuilder(
    builder: (context, setState) => SpReceivePage(
      copy: (
        title: 'Receive',
        reusableTab: 'Silent Payment',
        taprootTab: 'Taproot',
        reusableStatus: AtlasWalletScope.of(context).silentAutoScan
            ? 'Automatic scanning is on'
            : 'Manual scan required',
        reusableInfo: 'This address is reusable. Incoming payments appear after they confirm and are scanned.',
        reusableUnavailable: 'Reusable address unavailable. Pull to refresh or reopen the wallet.',
        taprootHeadline: 'A standard address',
        taprootInfo: 'Standard Bitcoin address. Funds appear immediately on-chain. Generate a new one for each payment to avoid address reuse.',
        generate: 'Generate address',
        generateNew: 'Generate new address',
        qrLabel: 'QR Code',
        shareLabel: 'Share',
        copyLabel: 'Copy',
        copiedMessage: 'Copied to clipboard',
      ),
      reusableAddress: spDemoReusableAddress,
      taprootAddress: index == 0
          ? ''
          : spDemoTaprootAddresses[(index - 1) % spDemoTaprootAddresses.length],
      isLoading: false,
      onGenerate: () => setState(() => index++),
      onClose: () =>
          AtlasLink.back(context, fallbackEntryId: 'tools-sp-wallet-detail'),
    ),
  );
}

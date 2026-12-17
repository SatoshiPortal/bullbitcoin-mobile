import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/sp_fixture.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class SpTransactionFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SpTransactionFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    initialParentEntryId: 'tools-sp-wallet-detail',
    builder: (context) {
      final hidden = AtlasWalletScope.of(context).hideAmounts;
      return SpTransactionPage(
        title: 'Incoming payment',
        isIncoming: true,
        isVerificationFailed: false,
        status: 'Verifying',
        statusLabel: 'Status',
        amount: hidden ? '**' : '42,000',
        unit: 'SATS',
        hideSign: hidden,
        rows: const [
          SpTransactionTextRow(
            label: 'Network',
            value: 'Silent Payments',
            singleLineLabel: true,
          ),
          SpTransactionTextRow(
            label: 'Block',
            value: '900001',
            singleLineLabel: true,
          ),
        ],
        transactionIdLabel: 'Transaction ID',
        transactionId: SpTransactionIdentifier(
          title: 'Transaction ID',
          value: spDemoTxId,
          copyLabel: 'Copy',
          copiedMessage: 'Copied to clipboard',
          explorerLabel: 'View in explorer',
          onExplorer: () {},
          shareLabel: 'Share',
          onShare: () {},
        ),
        onOpenValidation: () =>
            AtlasLink.open(context, 'tools-sp-header-validation'),
        showBackButton: true,
        onClose: () =>
            AtlasLink.back(context, fallbackEntryId: 'tools-sp-wallet-detail'),
      );
    },
  );
}

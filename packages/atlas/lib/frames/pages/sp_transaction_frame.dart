import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/sp_fixture.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class SpTransactionFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SpTransactionFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => SpTransactionView(
      title: 'Transaction',
      isIncoming: true,
      isVerificationFailed: false,
      status: 'Verifying',
      amount: '42,000 sats',
      rows: const [
        BullDetailsTableItem(label: 'Direction', displayValue: 'Received'),
        BullDetailsTableItem(label: 'Amount', displayValue: '42,000 sats'),
        BullDetailsTableItem(label: 'Block', displayValue: '900001'),
      ],
      transactionIdLabel: 'Transaction ID',
      // Matches the app's regtest transaction-id presentation.
      transactionId: const SelectableText(spDemoTxId),
      onOpenValidation: () =>
          AtlasLink.open(context, 'tools-sp-header-validation'),
      onClose: () =>
          AtlasLink.back(context, fallbackEntryId: 'tools-sp-wallet-detail'),
    ),
  );
}

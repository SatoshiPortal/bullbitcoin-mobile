import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show StatefulBuilder;

class SendConsolidationFrame extends StatefulWidget {
  const SendConsolidationFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  State<SendConsolidationFrame> createState() => _SendConsolidationFrameState();
}

class _SendConsolidationFrameState extends State<SendConsolidationFrame> {
  bool _submitted = false;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    initialPathParameters: const {'walletId': 'demo-liquid'},
    builder: (_) => StatefulBuilder(
      builder: (context, setFixtureState) => ConsolidationPage(
        copy: const (
          title: 'Consolidate',
          description: 'Too many outputs can lead to an unstable wallet. Consolidating combines them into fewer to keep your wallet working properly.',
          unavailable: 'Your wallets could not be loaded. Check your connection and try again.',
          failedTitle: 'Consolidation failed',
          failedBody: 'An unexpected error occurred. Your funds are safe — no transaction was broadcast. Please try again.',
          outputs: 'Outputs',
          amount: 'Amount',
          networkFees: 'Network fees',
          transactions: 'Transactions',
          inProgress: 'Consolidating…',
          successTitle: 'Consolidation started',
          successBody: 'Your coins are being combined. This will complete once the network confirms.',
          done: 'Done',
        ),
        status: _submitted
            ? ConsolidationPageStatus.success
            : ConsolidationPageStatus.review,
        review: const (
          amount: '612 000 sats',
          fee: '960 sats',
          outputs: 48,
          transactions: 2,
        ),
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
        onSubmit: () => setFixtureState(() => _submitted = true),
      ),
    ),
  );
}

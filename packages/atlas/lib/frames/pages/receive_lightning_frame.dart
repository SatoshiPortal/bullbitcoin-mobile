import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/receive_fixture.dart';
import 'package:bull_ui/bull_ui.dart';

class ReceiveLightningFrame extends StatelessWidget {
  const ReceiveLightningFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    // The atlas walks through both amount routes before showing the demo QR.
    builder: (_) => const ReceiveAmountFixture(
      nextEntryId: 'receive-lightning-amount',
      backEntryId: 'home-wallet',
    ),
  );
}

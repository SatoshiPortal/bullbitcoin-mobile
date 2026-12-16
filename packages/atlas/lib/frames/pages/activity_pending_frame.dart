import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart' show StatefulBuilder;

class ActivityPendingFrame extends StatefulWidget {
  const ActivityPendingFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  State<ActivityPendingFrame> createState() => _ActivityPendingFrameState();
}

class _ActivityPendingFrameState extends State<ActivityPendingFrame> {
  static const _status = 'Pending in the mempool';
  bool _showingStatus = false;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (context) => StatefulBuilder(
      builder: (context, setPageState) {
        void close() =>
            AtlasLink.back(context, fallbackEntryId: 'activity-list');
        if (_showingStatus) {
          return TransactionPaymentStatus(
            data: TransactionPaymentStatusData(
              network: .bitcoin,
              direction: .outgoing,
              phase: .sending,
              progress: BullPaymentProgress(
                steps: ['Signing', 'Broadcasted', 'Confirmed'],
                completed: 1,
                sentStep: 1,
                currentState: .broadcast,
              ),
              status: _status,
            ),
            onClose: () => setPageState(() => _showingStatus = false),
          );
        }
        return TransactionDetailsViewPage(
          title: 'Bitcoin payment',
          onClose: close,
          fromHistory: false,
          onRefresh: () async {},
          heroData: (
            magnitude: '125,000',
            unit: 'sats',
            sign: BullAmountSign.debit,
            caption: 'Send',
            onToggleUnit: null,
          ),
          rowItems: const [
            BullDetailsTableItem(
              label: 'From wallet',
              displayValue: 'Secure Bitcoin',
            ),
            BullDetailsTableItem(
              label: 'Amount sent',
              displayValue: '125 000 sats',
            ),
            BullDetailsTableItem(
              label: 'Transaction fee',
              displayValue: '482 sats',
            ),
            BullDetailsTableItem(label: 'Status', displayValue: _status),
          ],
          actions: [
            BullStackAction(
              label: 'View status',
              onPressed: () => setPageState(() => _showingStatus = true),
            ),
          ],
        );
      },
    ),
  );
}

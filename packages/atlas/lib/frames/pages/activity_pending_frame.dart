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
        final motion =
            !MediaQuery.disableAnimationsOf(context) &&
            !MediaQuery.reduceMotionOf(context);
        final showingStatus = motion && _showingStatus;
        return TransactionDetailsStatusSwitcher(
          showingStatus: showingStatus,
          statusTitle: 'Payment status',
          loadingLabel: 'Loading details',
          onClose: close,
          statusData: motion
              ? TransactionPaymentStatusData(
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
                )
              : null,
          detailsAction: BullStackAction(
            label: 'View details',
            onPressed: () => setPageState(() => _showingStatus = false),
          ),
          details: TransactionDetailsViewPage(
            title: 'Bitcoin payment',
            onClose: close,
            fromHistory: false,
            onRefresh: () async {},
            hero: const (
              magnitude: '125,000',
              unit: 'SATS',
              sign: BullAmountSign.debit,
              muted: false,
              fiat: null,
              status: 'Send',
              statusTone: BullStatusTone.neutral,
              unitTooltip: null,
              onToggleUnit: null,
            ),
            rows: const [
              TransactionDetailsTextRow(
                label: 'From wallet',
                value: 'Secure Bitcoin',
              ),
              TransactionDetailsTextRow(
                label: 'Amount sent',
                value: '125 000 sats',
              ),
              TransactionDetailsTextRow(
                label: 'Transaction fee',
                value: '482 sats',
              ),
              TransactionDetailsTextRow(label: 'Status', value: _status),
            ],
            actions: [
              if (motion)
                BullStackAction(
                  label: 'View status',
                  onPressed: () => setPageState(() => _showingStatus = true),
                ),
            ],
          ),
        );
      },
    ),
  );
}

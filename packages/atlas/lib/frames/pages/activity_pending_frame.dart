import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/activity_details_fixture.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:transactions_pages/transactions_pages.dart'
    show
        TransactionDetailsNotice,
        TransactionDetailsStatusSwitcher,
        TransactionDetailsTextRow,
        TransactionDetailsViewPage,
        TransactionPaymentStatusData,
        transactionDetailsBitcoinHero;
import 'package:material_ui/material_ui.dart' show StatefulBuilder;
import 'package:primitives/primitives.dart';

class ActivityPendingFrame extends StatefulWidget {
  const ActivityPendingFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  State<ActivityPendingFrame> createState() => _ActivityPendingFrameState();
}

class _ActivityPendingFrameState extends State<ActivityPendingFrame> {
  static const _status = 'Pending in the mempool';
  bool _showingStatus = false;
  BitcoinUnit _unit = BitcoinUnit.sats;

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
                  amountSat: 125000,
                )
              : null,
          detailsAction: (
            label: 'View details',
            onPressed: () => setPageState(() => _showingStatus = false),
          ),
          details: TransactionDetailsViewPage(
            title: 'Bitcoin payment',
            onClose: close,
            fromHistory: false,
            onRefresh: simulateAtlasRefresh,
            hero: transactionDetailsBitcoinHero(
              context,
              sats: 125000,
              unit: _unit,
              sign: BullAmountSign.debit,
              muted: false,
              fiat: null,
              status: null,
              statusTone: BullStatusTone.neutral,
              onToggleUnit: () => setPageState(
                () => _unit = _unit == BitcoinUnit.sats
                    ? BitcoinUnit.btc
                    : BitcoinUnit.sats,
              ),
            ),
            rows: [
              activityIdentifier(
                context,
                'Transaction ID',
                activitySampleTxId,
                transactionId: true,
                hasExplorer: false,
              ),
              const TransactionDetailsTextRow(
                label: 'From wallet',
                value: 'Secure Bitcoin',
              ),
              activityIdentifier(
                context,
                'Address',
                activitySampleAddress,
                transactionId: false,
                hasExplorer: false,
              ),
              const TransactionDetailsTextRow(
                label: 'Status',
                value: _status,
                tone: BullStatusTone.warning,
              ),
              activityNetworkFee(estimate: false),
            ],
            extras: const [
              TransactionDetailsNotice(
                message: 'Waiting for the transaction',
                tone: BullNoticeTone.warning,
              ),
            ],
            actions: [
              if (motion)
                (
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

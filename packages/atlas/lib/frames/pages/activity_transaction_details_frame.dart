import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' show StatefulBuilder;

const _txId =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

class ActivityTransactionDetailsFrame extends StatefulWidget {
  const ActivityTransactionDetailsFrame({super.key, required this.entry});

  final AtlasEntry entry;

  @override
  State<ActivityTransactionDetailsFrame> createState() =>
      _ActivityTransactionDetailsFrameState();
}

class _ActivityTransactionDetailsFrameState
    extends State<ActivityTransactionDetailsFrame> {
  bool _showingStatus = false;

  @override
  Widget build(BuildContext context) {
    final entryId = widget.entry.id;
    return AtlasNavigableFrame(
      entry: widget.entry,
      initialPathParameters: switch (entryId) {
        'activity-order' => const {'orderId': 'atlas-order'},
        'activity-order-swap' => const {'localId': 'atlas-order-swap'},
        'activity-payjoin' => const {'payjoinId': 'atlas-payjoin'},
        _ => const {'txId': _txId},
      },
      builder: (context) => StatefulBuilder(
        builder: (context, setPageState) {
          final order = entryId == 'activity-order';
          final orderSwap = entryId == 'activity-order-swap';
          final fallback = entryId == 'activity-payjoin';
          final payjoin = fallback || entryId == 'activity-payjoin-tx';
          final linkId = GoRouterState.of(context).pathParameters['txId'];
          final incoming =
              order ||
              const {
                'sample-receive',
                'sample-savings',
                'sample-reserve',
              }.contains(linkId);
          final pending =
              fallback ||
              linkId == 'sample-pending' ||
              linkId == 'sample-change';
          final sats = switch (linkId) {
            'sample-receive' || 'sample-savings' => 125000,
            'sample-reserve' => 18000,
            'sample-change' => 52000,
            'sample-pending' => 24000,
            'sample-send' => 56000,
            _ => orderSwap ? 247500 : 250000,
          };
          final statusLabel = switch ((
            order,
            orderSwap,
            payjoin,
            fallback,
            incoming,
          )) {
            (true, _, _, _, _) => 'Funding',
            (_, true, _, _, _) => 'Completed',
            (_, _, _, true, _) => 'Payjoin aborted',
            (_, _, true, _, _) => 'Payjoin completed',
            (_, _, _, _, true) => 'Receive',
            _ => 'Send',
          };
          final steps = payjoin
              ? const ['Requested', 'Proposed', 'Broadcasted', 'Confirmed']
              : incoming
              ? const ['Payment detected', 'Confirmed']
              : const ['Signing', 'Broadcasted', 'Confirmed'];
          final motion =
              !MediaQuery.disableAnimationsOf(context) &&
              !MediaQuery.reduceMotionOf(context);
          final canSwitch = !order && !orderSwap && motion;
          final showingStatus = canSwitch && _showingStatus;
          void close() => AtlasLink.back(
            context,
            fallbackEntryId: order || orderSwap
                ? 'activity-exchange'
                : 'activity-list',
          );

          if (showingStatus) {
            return TransactionPaymentStatus(
              data: TransactionPaymentStatusData(
                network: payjoin ? .payjoin : .bitcoin,
                direction: incoming ? .incoming : .outgoing,
                phase: pending ? .sending : .success,
                progress: BullPaymentProgress(
                  steps: steps,
                  completed: payjoin ? 2 : 1,
                  currentState: incoming && !pending ? .active : .broadcast,
                  skippedAt: fallback ? 1 : null,
                  sentStep: payjoin
                      ? null
                      : incoming
                      ? 0
                      : 1,
                ),
                status: pending ? 'Pending in the mempool' : steps.last,
                fallbackChipLabel: fallback ? 'Without Payjoin' : null,
                explanation: fallback
                    ? 'The Payjoin did not complete: a standard Bitcoin transaction was broadcast instead.'
                    : null,
                amountSat: sats,
              ),
              onClose: () => setPageState(() => _showingStatus = false),
            );
          }

          return TransactionDetailsViewPage(
            title: 'Transaction details',
            onClose: close,
            fromHistory: true,
            onRefresh: () async {},
            heroData: order
                ? (
                    magnitude: '250.00',
                    unit: 'CAD',
                    sign: BullAmountSign.none,
                    caption: statusLabel,
                    onToggleUnit: null,
                  )
                : (
                    magnitude: sats.toString(),
                    unit: 'sats',
                    sign: incoming
                        ? BullAmountSign.credit
                        : BullAmountSign.debit,
                    caption: statusLabel,
                    onToggleUnit: null,
                  ),
            rowItems: order || orderSwap
                ? [
                    if (order)
                      const BullDetailsTableItem(
                        label: 'Order type',
                        displayValue: 'Funding',
                      ),
                    const BullDetailsTableItem(
                      label: 'Order number',
                      displayValue: '10482',
                    ),
                    if (orderSwap) ...[
                      const BullDetailsTableItem(
                        label: 'Payin amount',
                        displayValue: '250 000 sats',
                      ),
                      BullDetailsTableItem(
                        label: 'Payout amount',
                        displayValue: '$sats sats',
                      ),
                    ] else ...[
                      const BullDetailsTableItem(
                        label: 'Payin amount',
                        displayValue: '250.00 CAD',
                      ),
                      const BullDetailsTableItem(
                        label: 'Payout amount',
                        displayValue: '250.00 CAD',
                      ),
                      const BullDetailsTableItem(
                        label: 'Payin method',
                        displayValue: 'Interac e-Transfer',
                      ),
                      const BullDetailsTableItem(
                        label: 'Payout method',
                        displayValue: 'Balance',
                      ),
                    ],
                  ]
                : [
                    const BullDetailsTableItem(
                      label: 'Transaction ID',
                      displayValue: _txId,
                    ),
                    BullDetailsTableItem(
                      label: 'Status',
                      displayValue: statusLabel,
                    ),
                  ],
            actions: [
              if (canSwitch)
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
}

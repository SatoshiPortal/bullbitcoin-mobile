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
            (_, _, _, true, _) => null,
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

          return TransactionDetailsStatusSwitcher(
            showingStatus: showingStatus,
            statusTitle: 'Payment status',
            loadingLabel: 'Loading details',
            onClose: close,
            statusData: canSwitch
                ? TransactionPaymentStatusData(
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
                  )
                : null,
            detailsAction: (
              label: 'View details',
              onPressed: () => setPageState(() => _showingStatus = false),
            ),
            details: TransactionDetailsViewPage(
              title: 'Transaction details',
              onClose: close,
              fromHistory: true,
              onRefresh: () async {},
              hero: order
                  ? (
                      magnitude: '250.00',
                      unit: 'CAD',
                      sign: BullAmountSign.none,
                      muted: false,
                      fiat: null,
                      status: statusLabel,
                      statusTone: BullStatusTone.neutral,
                      unitTooltip: null,
                      onToggleUnit: null,
                    )
                  : (
                      magnitude: sats.toString(),
                      unit: 'SATS',
                      sign: incoming
                          ? BullAmountSign.credit
                          : BullAmountSign.debit,
                      muted: false,
                      fiat: null,
                      status: statusLabel,
                      statusTone: BullStatusTone.neutral,
                      unitTooltip: null,
                      onToggleUnit: null,
                    ),
              rows: order || orderSwap
                  ? [
                      if (order)
                        const TransactionDetailsTextRow(
                          label: 'Order type',
                          value: 'Funding',
                        ),
                      const TransactionDetailsTextRow(
                        label: 'Order number',
                        value: '10482',
                      ),
                      if (orderSwap) ...[
                        const TransactionDetailsTextRow(
                          label: 'Payin amount',
                          value: '250 000 sats',
                        ),
                        TransactionDetailsTextRow(
                          label: 'Payout amount',
                          value: '$sats sats',
                        ),
                      ] else ...[
                        const TransactionDetailsTextRow(
                          label: 'Payin amount',
                          value: '250.00 CAD',
                        ),
                        const TransactionDetailsTextRow(
                          label: 'Payout amount',
                          value: '250.00 CAD',
                        ),
                        const TransactionDetailsTextRow(
                          label: 'Payin method',
                          value: 'Interac e-Transfer',
                        ),
                        const TransactionDetailsTextRow(
                          label: 'Payout method',
                          value: 'Balance',
                        ),
                      ],
                    ]
                  : [
                      const TransactionDetailsTextRow(
                        label: 'Transaction ID',
                        value: _txId,
                      ),
                      if (linkId == 'sample-savings')
                        const TransactionDetailsTextRow(
                          label: 'To wallet',
                          value: 'Savings',
                        ),
                      if (incoming)
                        TransactionDetailsTextRow(
                          label: 'Amount received',
                          value: '${_formatSats(sats)} sats',
                        ),
                      if (fallback)
                        const TransactionDetailsTextRow(
                          label: 'Payjoin status',
                          value: 'Aborted',
                          tone: BullStatusTone.error,
                        )
                      else
                        TransactionDetailsTextRow(
                          label: 'Status',
                          value: pending
                              ? 'Pending in the mempool'
                              : (statusLabel ?? 'Confirmed'),
                        ),
                    ],
              actions: [
                if (canSwitch)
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

  static String _formatSats(int sats) {
    final s = sats.toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return buf.toString();
  }
}

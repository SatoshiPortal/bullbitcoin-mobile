import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:go_router/go_router.dart';

const _txId =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

class ActivityTransactionDetailsFrame extends StatelessWidget {
  const ActivityTransactionDetailsFrame({super.key, required this.entry});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    initialPathParameters: switch (entry.id) {
      'activity-order' => const {'orderId': 'atlas-order'},
      'activity-order-swap' => const {'localId': 'atlas-order-swap'},
      'activity-payjoin' => const {'payjoinId': 'atlas-payjoin'},
      _ => const {'txId': _txId},
    },
    builder: (_) => _TransactionFixture(entryId: entry.id),
  );
}

class _TransactionFixture extends StatefulWidget {
  const _TransactionFixture({required this.entryId});

  final String entryId;

  @override
  State<_TransactionFixture> createState() => _TransactionFixtureState();
}

class _TransactionFixtureState extends State<_TransactionFixture> {
  bool _showingStatus = false;

  @override
  Widget build(BuildContext context) {
    final entryId = widget.entryId;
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
        fallback || linkId == 'sample-pending' || linkId == 'sample-change';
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

    return TransactionDetailsPage(
      onClose: close,
      showingStatus: showingStatus,
      switcher: !canSwitch
          ? null
          : BullPaymentViewSwitch(
              showingStatus: showingStatus,
              statusLabel: 'Status',
              detailsLabel: 'Details',
              semanticsLabel: 'Transaction view',
              onStatus: () => setState(() => _showingStatus = true),
              onDetails: () => setState(() => _showingStatus = false),
            ),
      paymentStatus: canSwitch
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
      details: TransactionDetailsContent(
        title: 'Transaction details',
        onRefresh: simulateAtlasRefresh,
        onClose: close,
        isIncoming: incoming,
        isSwap: orderSwap,
        status: BullText(
          statusLabel,
          style: context.bullType.subtitle.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        amount: order
            ? BullText('250.00 CAD', style: context.bullType.headline)
            : BullAmount.signedSats(
                sats,
                interactive: false,
                style: context.bullType.headline.copyWith(
                  color: context.bull.secondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
        addNoteLabel: 'Add note',
        details: TransactionDetailsRows(
          rows: order || orderSwap
              ? [
                  if (order)
                    const TransactionDetailsRow(
                      label: 'Order type',
                      value: 'Funding',
                    ),
                  const TransactionDetailsRow(
                    label: 'Order number',
                    value: '10482',
                    copyValue: '10482',
                  ),
                  if (orderSwap) ...[
                    const TransactionDetailsRow(
                      label: 'Payin amount',
                      sats: 250000,
                    ),
                    TransactionDetailsRow(label: 'Payout amount', sats: sats),
                  ] else ...[
                    const TransactionDetailsRow(
                      label: 'Payin amount',
                      value: '250.00 CAD',
                    ),
                    const TransactionDetailsRow(
                      label: 'Payout amount',
                      value: '250.0 CAD',
                    ),
                    const TransactionDetailsRow(
                      label: 'Payin method',
                      value: 'Interac e-Transfer',
                    ),
                    const TransactionDetailsRow(
                      label: 'Payout method',
                      value: 'Balance',
                    ),
                  ],
                  const TransactionDetailsRow(
                    label: 'Payin status',
                    value: 'Completed',
                  ),
                  const TransactionDetailsRow(
                    label: 'Order status',
                    value: 'Completed',
                  ),
                  const TransactionDetailsRow(
                    label: 'Payout status',
                    value: 'Completed',
                  ),
                ]
              : [
                  TransactionDetailsRow(
                    label: 'Transaction ID',
                    copyValue: _txId,
                    valueWidget: TransactionDetailsId(
                      id: _txId,
                      title: 'Transaction ID',
                      copyLabel: 'Tap to copy',
                      copiedMessage: 'Copied to clipboard',
                      openUrl: (_) async {},
                    ),
                  ),
                  TransactionDetailsRow(
                    label: incoming ? 'To wallet' : 'From wallet',
                    value: linkId == 'sample-savings'
                        ? 'Savings'
                        : 'Secure Bitcoin',
                  ),
                  TransactionDetailsRow(
                    label: incoming ? 'Amount received' : 'Amount sent',
                    sats: sats,
                  ),
                  if (!incoming)
                    const TransactionDetailsRow(
                      label: 'Transaction fee',
                      sats: 482,
                    ),
                  TransactionDetailsRow(
                    label: 'Status',
                    value: pending ? 'Pending in the mempool' : 'Confirmed',
                  ),
                  if (payjoin) ...[
                    TransactionDetailsRow(
                      label: 'Payjoin status',
                      value: fallback ? 'Aborted' : 'Completed',
                      initiallyExpanded: true,
                      expansion: fallback
                          ? const TransactionDetailsExplanation(
                              message: 'Sent without Payjoin: the recipient did not complete the Payjoin, so a standard transaction was broadcast instead.',
                            )
                          : null,
                    ),
                    const TransactionDetailsRow(
                      label: 'Payjoin creation time',
                      value: 'Nov 28, 2026, 10:42 AM',
                    ),
                  ],
                ],
        ),
      ),
    );
  }
}

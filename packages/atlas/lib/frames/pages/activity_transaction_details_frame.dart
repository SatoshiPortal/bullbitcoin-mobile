import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/activity_details_fixture.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:atlas/frames/wallet_demo.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:transactions_pages/transactions_pages.dart'
    show
        TransactionDetailsCopyRow,
        TransactionDetailsNote,
        TransactionDetailsNotes,
        TransactionDetailsNotice,
        TransactionDetailsStatusSwitcher,
        TransactionDetailsTextRow,
        TransactionDetailsViewPage,
        TransactionPaymentStatusData,
        transactionDetailsBitcoinHero;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart'
    show MaterialLocalizations, StatefulBuilder, TimeOfDay;
import 'package:primitives/primitives.dart';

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
  BitcoinUnit? _unit;
  String? _note;

  @override
  Widget build(BuildContext context) {
    final entryId = widget.entry.id;
    return AtlasNavigableFrame(
      entry: widget.entry,
      initialPathParameters: switch (entryId) {
        'activity-order' => const {'orderId': 'atlas-order'},
        'activity-order-swap' => const {'localId': 'atlas-order-swap'},
        'activity-payjoin' => const {'payjoinId': 'atlas-payjoin'},
        _ => const {'txId': activitySampleTxId},
      },
      builder: (context) => StatefulBuilder(
        builder: (context, setPageState) {
          final order = entryId == 'activity-order';
          final orderSwap = entryId == 'activity-order-swap';
          final fallback = entryId == 'activity-payjoin';
          final payjoin = fallback || entryId == 'activity-payjoin-tx';
          final path = GoRouterState.of(context).pathParameters;
          final linkId = path['txId'];
          final session = AtlasWalletScope.of(context);
          final tx = entryId == 'activity-transaction'
              ? session.transactions
                    .where((tx) => tx.id == linkId || tx.txId == linkId)
                    .firstOrNull
              : null;
          final date = tx?.confirmedAt;
          final unit = _unit ?? session.unit;
          final liquid = tx?.walletId == demoLiquidWalletId;
          final buy = path['orderId'] == 'atlas-buy';
          final sell = path['orderId'] == 'atlas-sell';
          final funding = order && !buy && !sell;
          final incoming = tx != null
              ? tx.sats > 0
              : (order && !sell) ||
                    orderSwap ||
                    const {
                      'sample-receive',
                      'sample-savings',
                      'sample-reserve',
                    }.contains(linkId);
          final pending = tx != null
              ? date == null
              : fallback || linkId == 'sample-pending';
          final sats =
              tx?.sats.abs() ??
              switch (linkId) {
                'sample-receive' || 'sample-savings' => 125000,
                'sample-reserve' => 18000,
                'sample-pending' => 24000,
                'sample-send' => 56000,
                _ =>
                  buy
                      ? 150000
                      : sell
                      ? 200000
                      : orderSwap
                      ? 247500
                      : 250000,
              };
          final title = switch ((entryId, path['orderId'])) {
            ('activity-order', 'atlas-buy') => 'Bought Bitcoin',
            ('activity-order', 'atlas-sell') => 'Sold Bitcoin',
            ('activity-order', _) => 'Funding',
            ('activity-order-swap', _) => 'Transfer details',
            ('activity-payjoin-tx', _) => 'Payjoin sent',
            _ when pending => liquid ? 'Liquid payment' : 'Bitcoin payment',
            _ when incoming => 'Received',
            _ => 'Sent',
          };
          final txId =
              tx?.txId ??
              (linkId?.length == 64
                  ? linkId ?? activitySampleTxId
                  : activitySampleTxId);
          final walletLabel =
              demoWallet(tx?.walletId)?.title ??
              switch (linkId) {
                'sample-savings' => 'Savings',
                'sample-reserve' => 'Bitcoin Reserve',
                _ => 'Secure Bitcoin',
              };
          final note = _note;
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
                    network: payjoin
                        ? .payjoin
                        : liquid
                        ? .liquid
                        : .bitcoin,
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
              title: title,
              onClose: close,
              fromHistory: true,
              onRefresh: simulateAtlasRefresh,
              hero: funding
                  ? (
                      magnitude: r'C$250.00',
                      unit: null,
                      sign: BullAmountSign.credit,
                      muted: false,
                      fiat: null,
                      status: 'Completed',
                      statusTone: BullStatusTone.success,
                      unitTooltip: null,
                      onToggleUnit: null,
                    )
                  : transactionDetailsBitcoinHero(
                      context,
                      sats: sats,
                      unit: unit,
                      sign: incoming
                          ? BullAmountSign.credit
                          : BullAmountSign.debit,
                      muted: false,
                      fiat: null,
                      status: order
                          ? 'Completed'
                          : orderSwap
                          ? 'Credited to destination'
                          : null,
                      statusTone: order
                          ? BullStatusTone.success
                          : BullStatusTone.neutral,
                      onToggleUnit: () => setPageState(
                        () => _unit = unit == BitcoinUnit.sats
                            ? BitcoinUnit.btc
                            : BitcoinUnit.sats,
                      ),
                    ),
              rows: [
                if (!pending || order)
                  TransactionDetailsTextRow(
                    label: 'Date',
                    value: date == null
                        ? 'Dec 16, 2026, 9:41 AM'
                        : '${MaterialLocalizations.of(context).formatShortDate(date)}, '
                              '${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(date))}',
                    singleLine: true,
                  ),
                if (funding)
                  const TransactionDetailsCopyRow(
                    label: 'Order number',
                    value: '10482',
                    copiedMessage: activityCopiedMessage,
                  )
                else
                  activityIdentifier(
                    context,
                    'Transaction ID',
                    txId,
                    transactionId: true,
                    hasExplorer: true,
                  ),
                if (orderSwap) ...[
                  const TransactionDetailsTextRow(
                    label: 'To wallet',
                    value: 'Savings',
                  ),
                  const TransactionDetailsTextRow(
                    label: 'From Secure Bitcoin',
                    value: '−250,000 sats',
                    wideLabel: true,
                  ),
                ] else if (!funding)
                  TransactionDetailsTextRow(
                    label: incoming ? 'To wallet' : 'From wallet',
                    value: walletLabel,
                  ),
                if (!funding)
                  activityIdentifier(
                    context,
                    'Address',
                    tx?.address ?? activitySampleAddress,
                    transactionId: false,
                    hasExplorer: !order,
                  ),
                if (!funding)
                  TransactionDetailsTextRow(
                    label: 'Status',
                    value: pending ? 'Pending' : 'Confirmed',
                    tone: pending
                        ? BullStatusTone.warning
                        : BullStatusTone.success,
                  ),
                if (order || orderSwap) ...[
                  if (!funding)
                    const TransactionDetailsCopyRow(
                      label: 'Order number',
                      value: '10482',
                      copiedMessage: activityCopiedMessage,
                    ),
                  if (order) ...[
                    TransactionDetailsTextRow(
                      label: 'Pay-in method',
                      value: sell
                          ? 'Bitcoin On-Chain'
                          : 'Email Money Transfer (CAD)',
                    ),
                    TransactionDetailsTextRow(
                      label: 'Payout method',
                      value: buy ? 'Bitcoin On-Chain' : 'CAD Balance',
                    ),
                    TransactionDetailsTextRow(
                      label: sell ? 'Recipient amount' : 'Pay-in amount',
                      value: funding ? '250.00 CAD' : '125.00 CAD',
                    ),
                  ] else ...[
                    const TransactionDetailsTextRow(
                      label: 'Transfer status',
                      value: 'Completed',
                    ),
                    const TransactionDetailsTextRow(
                      label: 'Pay-in status',
                      value: 'Completed',
                    ),
                    const TransactionDetailsTextRow(
                      label: 'Payout status',
                      value: 'Completed',
                    ),
                  ],
                ],
                if (payjoin) ...[
                  const TransactionDetailsCopyRow(
                    label: 'Payjoin URI',
                    value: 'bitcoin:bc1qdemorecipient80x09rz369jmr5l5?amount=0.0025',
                    copiedMessage: activityCopiedMessage,
                  ),
                  TransactionDetailsTextRow(
                    label: 'Payjoin status',
                    value: fallback ? 'Aborted' : 'Completed',
                    tone: fallback
                        ? BullStatusTone.error
                        : BullStatusTone.success,
                  ),
                ],
                if (!funding && !incoming) activityNetworkFee(estimate: false),
              ],
              extras: [
                if (fallback)
                  const TransactionDetailsNotice(
                    message: 'Sent without Payjoin: the recipient did not complete the Payjoin, so a standard transaction was broadcast instead.',
                    tone: BullNoticeTone.warning,
                  ),
                if (note != null)
                  TransactionDetailsNotes(
                    children: [
                      TransactionDetailsNote(
                        note: note,
                        label: 'Note',
                        deleteLabel: 'Delete',
                        onDelete: () => setPageState(() => _note = null),
                        copiedMessage: activityCopiedMessage,
                        copyLabel: 'Copy',
                      ),
                    ],
                  ),
              ],
              actions: [
                if (!funding)
                  (
                    label: 'Add note',
                    onPressed: () async {
                      final note = await TransactionDetailsViewPage.editNote(
                        context,
                        title: 'Add note',
                        inputLabel: 'Note',
                        saveLabel: 'Save',
                      );
                      if (note != null && context.mounted) {
                        setPageState(() => _note = note);
                      }
                    },
                  ),
                if (linkId == 'sample-pending')
                  (
                    label: 'Speed up',
                    onPressed: () => AtlasLink.follow(
                      context,
                      AtlasNavigationAction.accelerate,
                    ),
                  ),
                if (canSwitch)
                  (
                    label: 'View status',
                    onPressed: () => setPageState(() => _showingStatus = true),
                  ),
                if (order)
                  (
                    label: 'Ask about this order',
                    onPressed: () =>
                        AtlasLink.open(context, 'exchange-support-chat'),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

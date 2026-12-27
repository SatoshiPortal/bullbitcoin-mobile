import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/activity_details_fixture.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:atlas/frames/wallet_demo.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:transactions_pages/transactions_pages.dart';
import 'package:go_router/go_router.dart';
import 'package:primitives/primitives.dart';

/// The transaction, order, transfer and Payjoin details, each as its fixed
/// variants: the details, the details in the other unit, the payment status
/// and the details with a note.
class ActivityTransactionDetailsFrame extends StatelessWidget {
  const ActivityTransactionDetailsFrame({super.key, required this.entry});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) {
    final entryId = entry.id;
    return AtlasNavigableFrame(
      entry: entry,
      initialPathParameters: switch (entryId) {
        'activity-order' => const {'orderId': 'atlas-order'},
        'activity-order-swap' => const {'localId': 'atlas-order-swap'},
        'activity-payjoin' => const {'payjoinId': 'atlas-payjoin'},
        _ => const {'txId': activitySampleTxId},
      },
      builder: (context) {
        final order = entryId == 'activity-order';
        final orderSwap = entryId == 'activity-order-swap';
        final fallback = entryId == 'activity-payjoin';
        final payjoin = fallback || entryId == 'activity-payjoin-tx';
        final path = GoRouterState.of(context).pathParameters;
        final bitcoinOrder =
            order &&
            (path['orderId'] == 'atlas-buy' || path['orderId'] == 'atlas-sell');
        // The funding order has its own variants: its hero has no other unit.
        final variantId = bitcoinOrder ? 'activity-order-bitcoin' : entryId;
        final view = activityDetailsState(
          AtlasFixtureVariants.of(context, variantId, menuOf: entryId),
        );
        void change({bool? status, bool? otherUnit, bool? note}) =>
            AtlasFixtureVariants.select(
              context,
              variantId,
              activityDetailsVariant((
                status: status ?? view.status,
                otherUnit: otherUnit ?? view.otherUnit,
                note: note ?? view.note,
              )),
            );
        final linkId = path['txId'];
        final session = AtlasWalletScope.of(context);
        final tx = entryId == 'activity-transaction'
            ? session.transactions
                  .where((tx) => tx.id == linkId || tx.txId == linkId)
                  .firstOrNull
            : null;
        final date = tx?.confirmedAt;
        final otherUnit = view.otherUnit;
        final unit = otherUnit
            ? (session.unit == BitcoinUnit.sats
                  ? BitcoinUnit.btc
                  : BitcoinUnit.sats)
            : session.unit;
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
        final TransactionDetailsTitle title = switch ((
          entryId,
          path['orderId'],
        )) {
          ('activity-order', 'atlas-buy') => const .kind(.boughtBitcoin),
          ('activity-order', 'atlas-sell') => const .kind(.soldBitcoin),
          ('activity-order', _) => const .kind(.exchangeOrder),
          ('activity-order-swap', _) => const .kind(.transfer),
          ('activity-payjoin-tx', _) => const .kind(.payjoinSent),
          _ when pending =>
            liquid ? const .kind(.liquidPayment) : const .kind(.bitcoinPayment),
          _ when incoming => const .kind(.received),
          _ => const .kind(.sent),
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
        final copy = TransactionsLocalizations.of(context);
        final steps = payjoin
            ? [
                copy.paymentStatusPayjoinSetup,
                fallback
                    ? copy.paymentStatusPayjoinFailed
                    : copy.paymentStatusPayjoinReady,
                copy.paymentStatusSent,
                copy.paymentStatusConfirmed,
              ]
            : [
                if (!incoming)
                  liquid
                      ? copy.paymentStatusSigning
                      : copy.paymentStatusSending,
                switch ((incoming, liquid)) {
                  (true, true) => copy.paymentStatusPaymentDetected,
                  (true, false) => copy.paymentStatusIncoming,
                  (false, true) => copy.paymentStatusBroadcasted,
                  (false, false) => copy.paymentStatusSent,
                },
                copy.paymentStatusConfirmed,
              ];
        final (
          TransactionPaymentText status,
          TransactionPaymentText? explanation,
        ) = switch ((liquid, incoming, pending)) {
          (true, _, true) => (const .word(.pendingMempool), null),
          (true, _, false) => (.text(steps.last), null),
          (false, true, true) => (
            const .word(.paymentIncoming),
            const .word(.paymentIncomingDetails),
          ),
          (false, true, false) => (
            const .word(.paymentReceived),
            const .word(.paymentReceivedDetails),
          ),
          (false, false, true) => (
            const .word(.paymentSent),
            .word(fallback ? .payjoinSendFailed : .paymentSentDetails),
          ),
          (false, false, false) => (
            const .word(.paymentConfirmed),
            const .word(.paymentConfirmedDetails),
          ),
        };
        final motion =
            !MediaQuery.disableAnimationsOf(context) &&
            !MediaQuery.reduceMotionOf(context);
        final canSwitch = !order && !orderSwap && motion;
        final showingStatus = canSwitch && view.status;
        void close() => AtlasLink.back(
          context,
          fallbackEntryId: order || orderSwap
              ? 'activity-exchange'
              : 'activity-list',
        );

        return TransactionDetailsStatusSwitcher(
          showingStatus: showingStatus,
          onClose: close,
          statusData: canSwitch
              ? TransactionPaymentStatusData(
                  network: liquid ? .liquid : .bitcoin,
                  direction: incoming ? .incoming : .outgoing,
                  phase: pending ? .sending : .success,
                  progress: transactionPaymentProgress(
                    steps: steps,
                    completed: payjoin ? 2 : 1,
                    currentState: incoming && !pending ? .active : .broadcast,
                    skippedAt: fallback ? 1 : null,
                    sentStep: payjoin
                        ? 2
                        : incoming
                        ? 0
                        : 1,
                  ),
                  status: status,
                  payjoin: payjoin && !fallback ? .ready : null,
                  explanation: explanation,
                  amountSat: sats,
                )
              : null,
          onViewDetails: () => change(status: false),
          details: TransactionDetailsViewPage(
            title: title,
            onClose: close,
            fromHistory: true,
            onRefresh: simulateAtlasRefresh,
            hero: funding
                ? transactionDetailsCurrencyHero(
                    context,
                    amount: 250,
                    currency: 'CAD',
                    sign: BullAmountSign.credit,
                    muted: false,
                    status: copy.coreSwapsStatusCompleted,
                    statusTone: BullStatusTone.success,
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
                        ? copy.coreSwapsStatusCompleted
                        : orderSwap
                        ? copy.txDetailsDestinationCredit
                        : null,
                    statusTone: order
                        ? BullStatusTone.success
                        : BullStatusTone.neutral,
                    onToggleUnit: () => change(otherUnit: !otherUnit),
                  ),
            rows: [
              if (!pending || order)
                TransactionDetailsDateRow(time: date ?? activitySampleTime),
              if (funding)
                const TransactionDetailsCopyRow(
                  label: .kind(.orderNumber),
                  value: activitySampleOrderNumber,
                )
              else
                activityIdentifier(
                  context,
                  const .kind(.transactionId),
                  txId,
                  transactionId: true,
                  hasExplorer: true,
                ),
              if (orderSwap) ...[
                const TransactionDetailsTextRow(
                  label: .kind(.toWallet),
                  value: 'Savings',
                ),
                const TransactionDetailsAmountRow(
                  label: .fromNamedWallet('Secure Bitcoin'),
                  amount: .sats(250000, sign: BullAmountSign.debit),
                ),
              ] else if (!funding)
                TransactionDetailsTextRow(
                  label: incoming
                      ? const .kind(.toWallet)
                      : const .kind(.fromWallet),
                  value: walletLabel,
                ),
              if (!funding)
                activityIdentifier(
                  context,
                  const .kind(.address),
                  tx?.address ?? activitySampleAddress,
                  transactionId: false,
                  hasExplorer: !order,
                ),
              if (!funding)
                TransactionDetailsTextRow(
                  label: const .kind(.status),
                  value: pending
                      ? copy.transactionStatusPending
                      : copy.paymentStatusConfirmed,
                  tone: pending
                      ? BullStatusTone.warning
                      : BullStatusTone.success,
                ),
              if (order || orderSwap) ...[
                if (!funding)
                  const TransactionDetailsCopyRow(
                    label: .kind(.orderNumber),
                    value: activitySampleOrderNumber,
                  ),
                if (order) ...[
                  TransactionDetailsTextRow(
                    label: const .kind(.payinMethod),
                    value: sell
                        ? 'Bitcoin On-Chain'
                        : 'Email Money Transfer (CAD)',
                  ),
                  TransactionDetailsTextRow(
                    label: const .kind(.payoutMethod),
                    value: buy ? 'Bitcoin On-Chain' : 'CAD Balance',
                  ),
                  TransactionDetailsAmountRow(
                    label: sell
                        ? const .kind(.recipientAmount)
                        : const .kind(.payinAmount),
                    amount: .currency(funding ? 250 : 125, 'CAD'),
                  ),
                ] else ...[
                  TransactionDetailsTextRow(
                    label: .kind(.transferStatus),
                    value: copy.coreSwapsStatusCompleted,
                  ),
                  TransactionDetailsTextRow(
                    label: .kind(.payinStatus),
                    value: copy.coreSwapsStatusCompleted,
                  ),
                  TransactionDetailsTextRow(
                    label: .kind(.payoutStatus),
                    value: copy.coreSwapsStatusCompleted,
                  ),
                ],
              ],
              if (payjoin) ...[
                const TransactionDetailsCopyRow(
                  label: .kind(.payjoinUri),
                  value: activitySamplePayjoinUri,
                ),
                TransactionDetailsTextRow(
                  label: const .kind(.payjoinStatus),
                  value: fallback
                      ? copy.transactionDetailLabelPayjoinAborted
                      : copy.coreSwapsStatusCompleted,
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
                  messages: [.kind(.payjoinSentWithout)],
                  tone: BullNoticeTone.warning,
                ),
              if (view.note)
                TransactionDetailsNotes(
                  children: [
                    TransactionDetailsNote(
                      note: activitySampleNote,
                      onDelete: () => change(note: false),
                    ),
                  ],
                ),
            ],
            actions: [
              if (!funding)
                (
                  kind: .addNote,
                  onPressed: () async {
                    final note = await TransactionDetailsViewPage.editNote(
                      context,
                    );
                    if (note != null && context.mounted) change(note: true);
                  },
                ),
              if (linkId == 'sample-pending')
                (
                  kind: .accelerate,
                  onPressed: () => AtlasLink.follow(
                    context,
                    AtlasNavigationAction.accelerate,
                  ),
                ),
              if (canSwitch)
                (kind: .viewStatus, onPressed: () => change(status: true)),
              if (order)
                (
                  kind: .askAboutOrder,
                  onPressed: () => AtlasLink.follow(
                    context,
                    AtlasNavigationAction.askAboutOrder,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

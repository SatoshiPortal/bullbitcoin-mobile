import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/activity_details_fixture.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:transactions_pages/transactions_pages.dart';
import 'package:primitives/primitives.dart';

/// A Bitcoin payment still in the mempool, as its fixed variants show it:
/// the details, the details in the other unit, and the payment status.
class ActivityPendingFrame extends StatelessWidget {
  const ActivityPendingFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final view = activityDetailsState(
        AtlasFixtureVariants.of(context, entry.id),
      );
      void change({bool? status, bool? otherUnit}) =>
          AtlasFixtureVariants.select(
            context,
            entry.id,
            activityDetailsVariant((
              status: status ?? view.status,
              otherUnit: otherUnit ?? view.otherUnit,
              note: false,
            )),
          );
      void close() => AtlasLink.back(context, fallbackEntryId: 'activity-list');
      final copy = TransactionsLocalizations.of(context);
      final motion =
          !MediaQuery.disableAnimationsOf(context) &&
          !MediaQuery.reduceMotionOf(context);
      final showingStatus = motion && view.status;
      return TransactionDetailsStatusSwitcher(
        showingStatus: showingStatus,
        onClose: close,
        statusData: motion
            ? TransactionPaymentStatusData(
                network: .bitcoin,
                direction: .outgoing,
                phase: .sending,
                progress: transactionPaymentProgress(
                  steps: [
                    copy.paymentStatusSending,
                    copy.paymentStatusSent,
                    copy.paymentStatusConfirmed,
                  ],
                  completed: 1,
                  sentStep: 1,
                  currentState: .broadcast,
                ),
                status: .word(.paymentSent),
                explanation: .on(.bitcoin, .paymentSentDetails),
                amountSat: 125000,
              )
            : null,
        onViewDetails: () => change(status: false),
        details: TransactionDetailsViewPage(
          title: const .kind(.bitcoinPayment),
          onClose: close,
          fromHistory: false,
          onRefresh: simulateAtlasRefresh,
          hero: transactionDetailsBitcoinHero(
            context,
            sats: 125000,
            unit: view.otherUnit ? BitcoinUnit.btc : BitcoinUnit.sats,
            sign: BullAmountSign.debit,
            muted: false,
            fiat: null,
            status: null,
            statusTone: BullStatusTone.neutral,
            onToggleUnit: () => change(otherUnit: !view.otherUnit),
          ),
          rows: [
            activityIdentifier(
              context,
              const .kind(.transactionId),
              activitySampleTxId,
              transactionId: true,
              hasExplorer: false,
            ),
            const TransactionDetailsTextRow(
              label: .kind(.fromWallet),
              value: 'Secure Bitcoin',
            ),
            activityIdentifier(
              context,
              const .kind(.address),
              activitySampleAddress,
              transactionId: false,
              hasExplorer: false,
            ),
            TransactionDetailsTextRow(
              label: const .kind(.status),
              value: TransactionPaymentWord.pendingMempool.resolve(context),
              tone: BullStatusTone.warning,
            ),
            activityNetworkFee(estimate: false),
          ],
          extras: const [
            TransactionDetailsNotice(
              messages: [.kind(.broadcastWaiting)],
              tone: BullNoticeTone.warning,
            ),
          ],
          actions: [
            if (motion)
              (kind: .viewStatus, onPressed: () => change(status: true)),
          ],
        ),
      );
    },
  );
}

import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/activity_details_fixture.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:atlas/frames/pages/swap_quote_fixture.dart';
import 'package:atlas/frames/pages/swap_status_fixture.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:transactions_pages/transactions_pages.dart';
import 'package:go_router/go_router.dart';
import 'package:primitives/primitives.dart';

final _swapTime = DateTime(2026, 12, 16, 14, 32);

class SwapStatusFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SwapStatusFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    initialPathParameters: const {'swapId': 'atlas-completed-swap'},
    builder: (context) {
      final location = GoRouterState.of(context);
      final hidden = AtlasWalletScope.of(context).hideAmounts;
      final extra = location.extra;
      final quote = extra is SwapQuoteFixture ? extra : swapDemoInternalQuote;
      final id = location.pathParameters['swapId'] ?? 'atlas-completed-swap';
      final returningHome =
          location.uri.queryParameters['returnHome'] == 'true';
      final fromHistory = location.uri.queryParameters['fromHistory'] == 'true';
      final form = swapStatusForm(
        AtlasFixtureVariants.of(
          context,
          entry.id,
          fallback: swapStatusVariant(
            returningHome ? SwapStatusState.pending : SwapStatusState.completed,
            btc: false,
          ),
        ),
      );
      final preparing = form.state == SwapStatusState.pending;
      final failed = form.state == SwapStatusState.failed;
      final adjusted = form.state == SwapStatusState.completedAdjusted;
      final complete = form.state == SwapStatusState.completed || adjusted;
      final funded = complete || form.state == SwapStatusState.funded;
      final observedCredit = complete && !quote.external
          ? (adjusted ? quote.adjustedCredit : quote.credit)
          : null;
      final canSwitch =
          !MediaQuery.disableAnimationsOf(context) &&
          !MediaQuery.reduceMotionOf(context);
      final showingStatus =
          canSwitch && location.uri.queryParameters['view'] != 'details';
      void close() {
        if (returningHome) {
          context.go(AtlasLink.locationOf('home-wallet'));
        } else {
          AtlasLink.back(context, fallbackEntryId: 'home-wallet');
        }
      }

      void switchView(String view) {
        context.go(
          Uri(
            path: location.uri.path,
            queryParameters: {...location.uri.queryParameters, 'view': view},
          ).toString(),
          extra: quote,
        );
      }

      final copy = TransactionsLocalizations.of(context);
      final progress =
          transactionPaymentProgress(
            steps: [
              copy.paymentStatusSendingLockup,
              if (failed)
                copy.paymentStatusFailed
              else
                copy.paymentStatusLockupSent,
              copy.paymentStatusClaimable,
              copy.paymentStatusClaimBroadcast,
              if (!quote.external) copy.paymentStatusConfirmed,
            ],
            completed: complete
                ? (quote.external ? 3 : 4)
                : failed || funded
                ? 1
                : 0,
            failedAt: failed ? 1 : null,
          ).copyWith(
            swapRoute: quote.fromLiquid
                ? BullSwapRoute.liquidToBitcoin
                : BullSwapRoute.bitcoinToLiquid,
          );
      final target = quote.fromLiquid
          ? BullPaymentNetwork.bitcoin
          : BullPaymentNetwork.liquid;
      final (
        TransactionPaymentText status,
        TransactionPaymentText explanation,
      ) = switch ((external: quote.external, complete, failed, funded)) {
        (external: true, true, _, _) => (
          const .word(.paymentSent),
          const .word(.chainPaid),
        ),
        (external: false, true, _, _) => (
          const .word(.swapConfirmed),
          .on(target, .swapSettled),
        ),
        (:final external, _, true, _) => (
          .word(external ? .paymentFailed : .swapFailed),
          const .word(.fundsNeverLeft),
        ),
        (:final external, _, _, true) => (
          .word(external ? .sendingPayment : .swapInProgress),
          .word(external ? .chainSwapping : .swapWaiting),
        ),
        (:final external, _, _, _) => (
          .word(external ? .sendingPayment : .swapInProgress),
          const .word(.swapSending),
        ),
      };
      final magnitude = quote.external
          ? quote.lockupAmount
          : observedCredit ?? quote.credit;
      final sign = quote.external
          ? BullAmountSign.debit
          : BullAmountSign.credit;
      final fiat = FormatAmount.reviewFiat(
        magnitude,
        'CAD',
        rate: swapDemoCadPerBitcoin,
        showAmount: !hidden,
      );
      final qualifier = quote.external
          ? (funded ? null : copy.txDetailsRequested)
          : observedCredit != null
          ? copy.txDetailsDestinationCredit
          : copy.txDetailsExpectedCredit;
      return TransactionDetailsStatusSwitcher(
        showingStatus: showingStatus,
        onClose: close,
        statusData: canSwitch
            ? TransactionPaymentStatusData(
                network: .boltz,
                direction: .outgoing,
                phase: complete
                    ? .success
                    : failed
                    ? .failed
                    : .sending,
                progress: progress,
                status: status,
                title: quote.external ? null : const .word(.titleSwap),
                route: [
                  quote.fromLiquid
                      ? BullPaymentNetwork.liquid
                      : BullPaymentNetwork.bitcoin,
                  target,
                ],
                explanation: explanation,
                amountSat: magnitude,
                fiatEquivalent: fiat,
              )
            : null,
        onViewDetails: () => switchView('details'),
        details: TransactionDetailsViewPage(
          title: const .kind(.transfer),
          fromHistory: fromHistory,
          onClose: close,
          onRefresh: simulateAtlasRefresh,
          hero: transactionDetailsBitcoinHero(
            context,
            sats: magnitude,
            unit: form.btc ? BitcoinUnit.btc : BitcoinUnit.sats,
            sign: sign,
            muted: false,
            fiat: fiat,
            status: qualifier,
            statusTone: .neutral,
            onToggleUnit: () =>
                AtlasFixtureVariants.select(context, entry.id, form.toggleUnit),
          ),
          rows: [
            TransactionDetailsDateRow(time: _swapTime),
            if (funded)
              TransactionDetailsIdentifierRow(
                label: const .kind(.transactionId),
                value: activitySampleTxId,
                transactionId: true,
                onShare: () {},
                onExplorer: () {},
              )
            else
              TransactionDetailsCopyRow(
                label: const .kind(.transferId),
                value: id,
              ),
            if (!quote.external) ...[
              TransactionDetailsTextRow(
                label: const .kind(.toWallet),
                value: quote.destinationWallet,
              ),
              TransactionDetailsAmountRow(
                label: .fromNamedWallet(quote.fromLabel),
                amount: .sats(quote.debit, sign: BullAmountSign.debit),
              ),
            ] else
              TransactionDetailsTextRow(
                label: const .kind(.fromWallet),
                value: quote.fromLabel,
              ),
            if (quote.externalAddress case final address?)
              TransactionDetailsIdentifierRow(
                label: const .kind(.address),
                value: address,
                transactionId: false,
                onShare: () {},
                onExplorer: () {},
              ),
            if (funded)
              TransactionDetailsCopyRow(
                label: const .kind(.transferId),
                value: id,
              ),
            TransactionDetailsTextRow(
              label: const .kind(.transferStatus),
              value: complete
                  ? copy.coreSwapsStatusCompleted
                  : failed
                  ? copy.coreSwapsStatusFailed
                  : funded
                  ? copy.transactionStatusInProgress
                  : copy.transactionStatusPending,
              tone: complete
                  ? .success
                  : failed
                  ? .error
                  : .warning,
            ),
            TransactionDetailsFeeRow(
              fees: [
                (
                  label: const .kind(.lockupNetworkFee),
                  amount: .sats(
                    SwapQuoteFixture.lockupFee(quote.fromLiquid),
                    sign: BullAmountSign.debit,
                  ),
                ),
                (
                  label: const .kind(.receiveNetworkFee),
                  amount: .sats(quote.claimFee, sign: BullAmountSign.debit),
                ),
                (
                  label: const .kind(.serverNetworkFees),
                  amount: .sats(quote.serverFee, sign: BullAmountSign.debit),
                ),
                (
                  label: const .kind(.transferFee),
                  amount: .sats(quote.providerFee, sign: BullAmountSign.debit),
                ),
                if (adjusted)
                  (
                    label: const .kind(.feeAdjustment),
                    amount: .sats(17, sign: BullAmountSign.debit),
                  ),
              ],
              estimate: !funded,
              total: .sats(
                adjusted ? quote.adjustedTotalFees : quote.totalFees,
                sign: BullAmountSign.debit,
              ),
              afterTotal: [
                (
                  label: const .kind(.lockupAmount),
                  amount: .sats(quote.lockupAmount, sign: BullAmountSign.debit),
                ),
                if (observedCredit != null)
                  (
                    label: const .kind(.received),
                    amount: .sats(observedCredit, sign: BullAmountSign.credit),
                  ),
              ],
              explanation: .payment,
            ),
          ],
          extras: [
            if (preparing || (funded && !complete))
              TransactionDetailsNotice(
                messages: [
                  const .kind(.swapDoNotUninstall),
                  const .kind(.swapOpenWithin24h),
                  .kind(preparing ? .swapChainPending : .swapChainPaid),
                ],
                tone: .warning,
              ),
            if (failed)
              const TransactionDetailsNotice(
                messages: [.kind(.swapChainFailed)],
                tone: .error,
              ),
          ],
          actions: [
            if (canSwitch)
              (kind: .viewStatus, onPressed: () => switchView('status')),
          ],
        ),
      );
    },
  );
}

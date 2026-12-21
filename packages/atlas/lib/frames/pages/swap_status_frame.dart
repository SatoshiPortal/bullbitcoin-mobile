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
import 'package:bull_ui/pages.dart';
import 'package:go_router/go_router.dart';
import 'package:primitives/primitives.dart';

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
      // The rows carry formatted amounts, so the frame hides them itself.
      String debit(int sats) => hidden ? '••••' : swapDemoDebit(sats);
      String credit(int sats) => hidden ? '••••' : swapDemoCredit(sats);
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

      final progress = transactionSwapProgress(
        steps: [
          'Sending lockup',
          'Lockup sent',
          'Claimable',
          'Claim broadcast',
          if (!quote.external) 'Confirmed',
        ],
        completed: complete
            ? (quote.external ? 3 : 4)
            : failed || funded
            ? 1
            : 0,
        failedAt: failed ? 1 : null,
      );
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
          ? (funded ? null : 'Requested amount')
          : observedCredit != null
          ? 'Credited to destination'
          : 'Expected credit';
      return TransactionDetailsStatusSwitcher(
        showingStatus: showingStatus,
        statusTitle: 'Transaction status',
        loadingLabel: 'Loading',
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
                status: complete
                    ? (quote.external ? 'Claim broadcast' : 'Confirmed')
                    : failed
                    ? 'Failed'
                    : funded
                    ? 'Lockup sent'
                    : 'Sending lockup',
                amountSat: magnitude,
                amountSign: sign,
                fiatEquivalent: fiat,
                amountQualifier: quote.external
                    ? (funded ? null : 'Requested amount')
                    : observedCredit != null
                    ? null
                    : 'Expected destination credit',
              )
            : null,
        detailsAction: (
          label: 'Details',
          onPressed: () => switchView('details'),
        ),
        details: TransactionDetailsViewPage(
          title: 'Transfer details',
          fromHistory: fromHistory,
          onClose: close,
          onRefresh: simulateAtlasRefresh,
          loadingLabel: 'Loading',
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
            const TransactionDetailsTextRow(
              label: 'Date',
              value: 'Dec 16, 2026, 2:32 PM',
              singleLine: true,
            ),
            if (funded)
              TransactionDetailsIdentifierRow(
                label: 'Transaction ID',
                value: activitySampleTxId,
                copyLabel: 'Copy',
                copiedMessage: activityCopiedMessage,
                transactionId: true,
                shareLabel: 'Share',
                onShare: () {},
                explorerLabel: 'View in explorer',
                onExplorer: () {},
              )
            else
              TransactionDetailsCopyRow(
                label: 'Transfer ID',
                value: id,
                copiedMessage: activityCopiedMessage,
              ),
            if (!quote.external) ...[
              TransactionDetailsTextRow(
                label: 'To wallet',
                value: quote.destinationWallet,
              ),
              TransactionDetailsTextRow(
                label: 'From ${quote.fromLabel}',
                value: debit(quote.debit),
                wideLabel: true,
              ),
            ] else
              TransactionDetailsTextRow(
                label: 'From wallet',
                value: quote.fromLabel,
              ),
            if (quote.externalAddress case final address?)
              TransactionDetailsIdentifierRow(
                label: 'Address',
                value: address,
                copyLabel: 'Copy',
                copiedMessage: activityCopiedMessage,
                transactionId: false,
                shareLabel: 'Share',
                onShare: () {},
                explorerLabel: 'View in explorer',
                onExplorer: () {},
              ),
            if (funded)
              TransactionDetailsCopyRow(
                label: 'Transfer ID',
                value: id,
                copiedMessage: activityCopiedMessage,
              ),
            TransactionDetailsTextRow(
              label: 'Transfer status',
              value: complete
                  ? 'Completed'
                  : failed
                  ? 'Failed'
                  : funded
                  ? 'In Progress'
                  : 'Pending',
              tone: complete
                  ? .success
                  : failed
                  ? .error
                  : .warning,
            ),
            TransactionDetailsFeeRow(
              label: 'Fees',
              title: 'Fee details',
              fees: [
                (
                  label: 'Lockup network fee',
                  value: debit(SwapQuoteFixture.lockupFee(quote.fromLiquid)),
                ),
                (label: 'Receive network fee', value: debit(quote.claimFee)),
                (label: 'Server network fees', value: debit(quote.serverFee)),
                (label: 'Swap fee', value: debit(quote.providerFee)),
                if (adjusted) (label: 'Fee adjustment', value: debit(17)),
              ],
              total: (
                label: funded ? 'Total fees' : 'Estimated total fees',
                value: debit(
                  adjusted ? quote.adjustedTotalFees : quote.totalFees,
                ),
              ),
              afterTotal: [
                (label: 'Lockup amount', value: debit(quote.lockupAmount)),
                if (observedCredit != null)
                  (label: 'Received', value: credit(observedCredit)),
              ],
              explanation: 'Fee amounts shown are for this payment.',
            ),
          ],
          extras: [
            if (preparing || (funded && !complete))
              TransactionDetailsNotice(
                message:
                    'Do not uninstall the app until the swap completes.\n\nOpen the app within 24 hours to complete your swap.\n\n${preparing ? 'Swap is not yet initialized.' : "Waiting for swap provider's payment to receive confirmation. This may take a while to complete."}',
                tone: .warning,
              ),
            if (failed)
              const TransactionDetailsNotice(
                message: 'Swap Failed.',
                tone: .error,
              ),
          ],
          actions: [
            if (canSwitch)
              (label: 'Status', onPressed: () => switchView('status')),
          ],
        ),
      );
    },
  );
}

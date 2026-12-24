import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/activity_details_fixture.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:atlas/frames/pages/swap_quote_fixture.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:transactions_pages/transactions_pages.dart'
    show
        TransactionDetailsCopyRow,
        TransactionDetailsFeeRow,
        TransactionDetailsIdentifierRow,
        TransactionDetailsNotice,
        TransactionDetailsStatusSwitcher,
        TransactionDetailsTextRow,
        TransactionDetailsViewPage,
        TransactionPaymentStatusData,
        transactionDetailsBitcoinHero,
        transactionSwapProgress;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' show StatefulBuilder;
import 'package:primitives/primitives.dart';

class SwapStatusFrame extends StatefulWidget {
  final AtlasEntry entry;

  const SwapStatusFrame({required this.entry, super.key});

  @override
  State<SwapStatusFrame> createState() => _SwapStatusFrameState();
}

class _SwapStatusFrameState extends State<SwapStatusFrame> {
  bool? _status;
  var _statusHasOpened = false;
  var _unit = BitcoinUnit.sats;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    initialPathParameters: const {'swapId': 'atlas-completed-swap'},
    builder: (context) => StatefulBuilder(
      builder: (context, refresh) {
        final location = GoRouterState.of(context);
        final extra = location.extra;
        final quote = extra is SwapQuoteFixture
            ? extra
            : const SwapQuoteFixture();
        final id = location.pathParameters['swapId'] ?? 'atlas-completed-swap';
        final returningHome =
            location.uri.queryParameters['returnHome'] == 'true';
        final fromHistory =
            location.uri.queryParameters['fromHistory'] == 'true';
        final state = AtlasFixtureVariants.of(
          context,
          widget.entry.id,
          fallback: returningHome ? 'pending' : 'completed',
        );
        final preparing = state == 'pending';
        final failed = state == 'failed';
        final adjusted = state == 'completed-adjusted';
        final complete = state == 'completed' || adjusted;
        final funded = complete || state == 'funded';
        final observedCredit = complete && !quote.external
            ? quote.credit - (adjusted ? 17 : 0)
            : null;
        final adjustment = observedCredit == null
            ? 0
            : quote.credit - observedCredit;
        final canSwitch =
            !MediaQuery.disableAnimationsOf(context) &&
            !MediaQuery.reduceMotionOf(context);
        final showingStatus =
            canSwitch &&
            (_status ?? location.uri.queryParameters['view'] != 'details');
        if (showingStatus) _statusHasOpened = true;
        void close() {
          if (returningHome) {
            context.go(AtlasLink.locationOf('home-wallet'));
          } else {
            AtlasLink.back(context, fallbackEntryId: 'home-wallet');
          }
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
        final fiat = FormatAmount.fiat(
          magnitude * swapDemoCadPerBitcoin / 100000000,
          'CAD',
          simpleFormat: true,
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
          statusData: _statusHasOpened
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
            onPressed: () => refresh(() => _status = false),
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
              unit: _unit,
              sign: sign,
              muted: false,
              fiat: fiat,
              status: qualifier,
              statusTone: .neutral,
              onToggleUnit: () => refresh(() {
                _unit = _unit == BitcoinUnit.sats
                    ? BitcoinUnit.btc
                    : BitcoinUnit.sats;
              }),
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
                  value: swapDemoDebit(quote.debit),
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
                  ...quote.feeLines,
                  if (adjustment != 0)
                    (
                      label: 'Fee adjustment',
                      value: adjustment > 0
                          ? swapDemoDebit(adjustment)
                          : swapDemoCredit(-adjustment),
                    ),
                ],
                total: (
                  label: funded ? 'Total fees' : 'Estimated total fees',
                  value: swapDemoDebit(quote.totalFees + adjustment),
                ),
                afterTotal: [
                  (
                    label: 'Lockup amount',
                    value: swapDemoDebit(quote.lockupAmount),
                  ),
                  if (observedCredit != null)
                    (label: 'Received', value: swapDemoCredit(observedCredit)),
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
                (
                  label: 'Status',
                  onPressed: () => refresh(() => _status = true),
                ),
            ],
          ),
        );
      },
    ),
  );
}

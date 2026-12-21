import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/activity_details_fixture.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:atlas/frames/pages/swap_quote_fixture.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' show StatefulBuilder;
import 'package:primitives/primitives.dart';

final _swapTime = DateTime(2026, 12, 16, 14, 32);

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
                      ? .text(quote.external ? 'Claim broadcast' : 'Confirmed')
                      : failed
                      ? .word(.failed)
                      : funded
                      ? const .text('Lockup sent')
                      : const .text('Sending lockup'),
                  amountSat: magnitude,
                  amountSign: sign,
                  fiatEquivalent: fiat,
                  amountQualifier: quote.external
                      ? (funded ? null : const .word(.amountRequested))
                      : observedCredit != null
                      ? null
                      : const .word(.amountExpectedCredit),
                )
              : null,
          onViewDetails: () => refresh(() => _status = false),
          details: TransactionDetailsViewPage(
            title: const .kind(.transfer),
            fromHistory: fromHistory,
            onClose: close,
            onRefresh: simulateAtlasRefresh,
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
                  label: const .text('Transfer ID'),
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
                  label: const .text('Transfer ID'),
                  value: id,
                ),
              TransactionDetailsTextRow(
                label: const .text('Transfer status'),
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
                    label: const .text('Swap fee'),
                    amount: .sats(
                      quote.totalFees -
                          SwapQuoteFixture.lockupFee(quote.fromLiquid) -
                          quote.claimFee -
                          quote.serverFee,
                      sign: BullAmountSign.debit,
                    ),
                  ),
                  if (adjustment != 0)
                    (
                      label: const .kind(.feeAdjustment),
                      amount: .sats(
                        adjustment.abs(),
                        sign: adjustment > 0
                            ? BullAmountSign.debit
                            : BullAmountSign.credit,
                      ),
                    ),
                ],
                estimate: !funded,
                total: .sats(
                  quote.totalFees + adjustment,
                  sign: BullAmountSign.debit,
                ),
                afterTotal: [
                  (
                    label: const .kind(.lockupAmount),
                    amount: .sats(
                      quote.lockupAmount,
                      sign: BullAmountSign.debit,
                    ),
                  ),
                  if (observedCredit != null)
                    (
                      label: const .kind(.received),
                      amount: .sats(
                        observedCredit,
                        sign: BullAmountSign.credit,
                      ),
                    ),
                ],
                explanation: .payment,
              ),
            ],
            extras: [
              if (preparing || (funded && !complete))
                TransactionDetailsNotice(
                  messages: [
                    const .text(
                      'Do not uninstall the app until the swap completes.',
                    ),
                    const .text(
                      'Open the app within 24 hours to complete your swap.',
                    ),
                    .text(
                      preparing ? 'Swap is not yet initialized.' : "Waiting for swap provider's payment to receive confirmation. This may take a while to complete.",
                    ),
                  ],
                  tone: .warning,
                ),
              if (failed)
                const TransactionDetailsNotice(
                  messages: [.text('Swap Failed.')],
                  tone: .error,
                ),
            ],
            actions: [
              if (canSwitch)
                (
                  kind: .viewStatus,
                  onPressed: () => refresh(() => _status = true),
                ),
            ],
          ),
        );
      },
    ),
  );
}

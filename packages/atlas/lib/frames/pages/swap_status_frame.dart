import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/activity_details_fixture.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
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
  var _unit = BitcoinUnit.sats;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    initialPathParameters: const {'swapId': 'atlas-completed-swap'},
    builder: (context) => StatefulBuilder(
      builder: (context, refresh) {
        final location = GoRouterState.of(context);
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
        final complete = state == 'completed';
        final canSwitch =
            !MediaQuery.disableAnimationsOf(context) &&
            !MediaQuery.reduceMotionOf(context);
        final showingStatus =
            canSwitch &&
            (_status ?? location.uri.queryParameters['view'] != 'details');
        void close() {
          if (returningHome) {
            context.go(AtlasLink.locationOf('home-wallet'));
          } else {
            AtlasLink.back(context, fallbackEntryId: 'home-wallet');
          }
        }

        final progress = transactionSwapProgress(
          steps: const [
            'Sending lockup',
            'Lockup sent',
            'Claimable',
            'Claim broadcast',
            'Confirmed',
          ],
          completed: complete
              ? 4
              : failed
              ? 1
              : 0,
          failedAt: failed ? 1 : null,
        );
        final fiat = FormatAmount.fiat(124.481, 'CAD', simpleFormat: true);
        final qualifier = complete
            ? 'Credited to destination'
            : 'Expected credit';
        return TransactionDetailsStatusSwitcher(
          showingStatus: showingStatus,
          statusTitle: 'Transaction status',
          loadingLabel: 'Loading',
          onClose: close,
          statusData: showingStatus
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
                      ? 'Confirmed'
                      : failed
                      ? 'Failed'
                      : 'Sending lockup',
                  amountSat: 124481,
                  amountSign: .credit,
                  fiatEquivalent: fiat,
                  amountQualifier: complete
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
              sats: 124481,
              unit: _unit,
              sign: .credit,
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
              if (complete)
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
              const TransactionDetailsTextRow(
                label: 'To wallet',
                value: 'Instant payments',
              ),
              const TransactionDetailsTextRow(
                label: 'From Secure Bitcoin',
                value: '−125,400 sats',
                wideLabel: true,
              ),
              if (complete)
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
                    : 'Pending',
                tone: complete
                    ? .success
                    : failed
                    ? .error
                    : .warning,
              ),
              const TransactionDetailsFeeRow(
                label: 'Fees',
                title: 'Fee details',
                fees: [
                  (label: 'Lockup network fee', value: '−400 sats'),
                  (label: 'Receive network fee', value: '−23 sats'),
                  (label: 'Server network fees', value: '−178 sats'),
                  (label: 'Swap fee', value: '−318 sats'),
                ],
                total: (label: 'Total fees', value: '−919 sats'),
                afterTotal: [
                  (label: 'Original funding', value: '−125,000 sats'),
                  (label: 'Expected credit', value: '+124,481 sats'),
                ],
                explanation: 'Fee amounts shown are for this payment.',
              ),
            ],
            extras: [
              if (preparing)
                const TransactionDetailsNotice(
                  message: 'Do not uninstall the app until the swap completes.\n\nOpen the app within 24 hours to complete your swap.\n\nSwap is not yet initialized.',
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

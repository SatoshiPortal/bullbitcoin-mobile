import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show SliverToBoxAdapter;
import 'package:primitives/primitives.dart' show BitcoinUnit;

import 'ark_amount_text.dart';
import 'ark_exit_steps.dart';
import 'ark_l10n.dart' show arkLocalizationsOf;
import 'ark_review_facts.dart';

/// The facts surface for an observed exit, separate from its animated status.
class ArkExitDetailsPage extends StatefulWidget {
  final BigInt? sats;
  final bool hidden;
  final String? claimTxid;
  final ArkExitDisplayStatus status;
  final bool hasClaimableHeight;
  final int? delayBlocksLeft;
  final bool showSteps;
  final bool stale;
  final BigInt? waitingSats;
  final bool feesTooHigh;
  final bool stuck;
  final bool offerStatus;
  final VoidCallback? onStatus;
  final VoidCallback onBack;
  final Future<void> Function()? onRefresh;

  const ArkExitDetailsPage({
    super.key,
    required this.sats,
    required this.hidden,
    this.claimTxid,
    required this.status,
    required this.hasClaimableHeight,
    this.delayBlocksLeft,
    required this.showSteps,
    required this.stale,
    this.waitingSats,
    this.feesTooHigh = false,
    this.stuck = false,
    this.offerStatus = false,
    this.onStatus,
    required this.onBack,
    required this.onRefresh,
  });

  @override
  State<ArkExitDetailsPage> createState() => _ArkExitDetailsPageState();
}

class _ArkExitDetailsPageState extends State<ArkExitDetailsPage> {
  final _refreshKey = GlobalKey<BullRefreshIndicatorState>();

  @override
  Widget build(BuildContext context) {
    final loc = arkLocalizationsOf(context);
    final refresh = widget.onRefresh;
    final paddedAmount = switch (widget.sats) {
      final sats? => Padding(
        padding: const EdgeInsets.only(bottom: BullSpacing.lg),
        child: BullAmountHero(
          amount: widget.hidden
              ? loc.arkHiddenAmount
              : bullSatsMagnitude(
                  sats.toInt(),
                  BitcoinUnit.sats,
                  bullDateLocale(context),
                ),
          unit: BitcoinUnit.sats.code.toUpperCase(),
          sign: widget.hidden ? BullAmountSign.none : BullAmountSign.debit,
          fiat: null,
        ),
      ),
      null => null,
    };
    final allSteps = arkExitStepsFor(
      loc,
      status: widget.status,
      hasClaimableHeight: widget.hasClaimableHeight,
      delayBlocksLeft: widget.delayBlocksLeft,
    );
    final steps = widget.showSteps ? allSteps : null;
    final failed = widget.status == ArkExitDisplayStatus.failed;
    final current = widget.offerStatus
        ? allSteps
              ?.where((step) => step.state == ArkExitStepState.current)
              .firstOrNull
              ?.detail
        : null;
    final explanations = [
      if (allSteps != null && widget.offerStatus) allSteps.first.detail,
      ?current,
      if (failed) loc.arkExitDetailFailed,
      if (widget.status == ArkExitDisplayStatus.unknown)
        loc.arkExitDetailUnknown,
      if (widget.stale) loc.arkStale,
      if (widget.waitingSats case final sats?
          when widget.status == ArkExitDisplayStatus.pending)
        loc.arkExitWaitingForFunds(
          arkObservedSatsText(context, sats, hidden: widget.hidden),
        ),
      if (widget.feesTooHigh && widget.status == ArkExitDisplayStatus.pending)
        loc.arkExitFeesTooHigh,
      if (widget.stuck && widget.status == ArkExitDisplayStatus.pending)
        loc.arkExitStuck,
    ];
    final explanation = explanations.isEmpty ? null : explanations.join('\n\n');
    final rows = [
      if (widget.claimTxid case final txid? when txid.isNotEmpty)
        BullDetailsTableItem(
          label: loc.arkClaimTxid,
          mutedLabel: true,
          displayWidget: BullTextLink(
            text: bullShortIdentifier(txid),
            textAlign: TextAlign.end,
            copyValue: txid,
            copiedMessage: loc.arkCopied,
            onLongPressHint: loc.arkCopy,
            onTap: () => BullBottomSheet.show<void>(
              context: context,
              child: BullIdentifierSheet(
                title: loc.arkClaimTxid,
                value: txid,
                copyLabel: loc.arkCopy,
                copiedMessage: loc.arkCopied,
                splitTransactionId: true,
              ),
            ),
          ),
        ),
      if (widget.status != ArkExitDisplayStatus.unknown)
        ArkReviewRow(
          label: loc.arkMovementStatus,
          value: arkExitDisplayStatusLabel(loc, widget.status),
        ),
    ];
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BullDetailsTable(framed: false, items: rows),
        if (explanation case final text?) ...[
          const Gap(BullSpacing.md),
          BullNotice(
            body: text,
            tone: failed ? BullNoticeTone.error : BullNoticeTone.warning,
            tinted: true,
          ),
        ],
        if (steps != null) ...[
          const Gap(BullSpacing.md),
          ArkExitSteps(steps: steps),
        ],
      ],
    );
    return BullPageShell(
      title: loc.arkExits,
      onBack: widget.onBack,
      scrollable: refresh == null,
      applyHorizontalPadding: refresh == null,
      body: refresh == null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [?paddedAmount, details],
            )
          : BullPullableBody(
              indicatorKey: _refreshKey,
              onRefresh: refresh,
              slowPlane: switch (paddedAmount) {
                final hero? => Padding(
                  padding: const EdgeInsets.fromLTRB(
                    BullSpacing.page,
                    BullSpacing.xs,
                    BullSpacing.page,
                    0,
                  ),
                  child: hero,
                ),
                null => null,
              },
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      BullSpacing.page,
                      widget.sats == null ? BullSpacing.xs : 0,
                      BullSpacing.page,
                      BullSpacing.xs,
                    ),
                    child: details,
                  ),
                ),
              ],
            ),
      footer: BullActionStack(
        primary: BullStackAction(
          label: loc.arkExitDone,
          onPressed: widget.onBack,
        ),
        secondary: [
          if (widget.offerStatus)
            BullStackAction(
              label: loc.arkExitViewStatus,
              onPressed: widget.onStatus,
            ),
        ],
      ),
    );
  }
}

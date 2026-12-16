import 'dart:async';

import 'package:ark/ark.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart'
    show Icons, IndexedStack, SliverToBoxAdapter, StackFit, TickerMode;
import 'package:primitives/primitives.dart';

import '../domain/ark_exit_candidates.dart';
import '../domain/ark_display_data_port.dart';

import '../../generated/l10n/ark_localizations.dart';
import '../presentation/ark_l10n.dart';
import '../ark_amount.dart';
import '../ark_exit_animation_policy.dart';

/// Observation and navigation only. Foreground reviews recheck spending rules.
class ArkExitsView extends StatefulWidget {
  final ArkSnapshot snapshot;
  final VoidCallback onReviewExit;
  final VoidCallback? onRefresh;
  final VoidCallback? onSendOnChain;
  final ArkDisplayData? displayData;

  /// How much the Secure Bitcoin wallet must receive before started exits
  /// can pay their next fees; null when they are not waiting for it.
  final Sats? waitingForFunds;

  /// Whether payment animations are on. Null: always on.
  final Future<bool> Function()? readPaymentAnimations;

  const ArkExitsView({
    super.key,
    required this.snapshot,
    required this.onReviewExit,
    this.onRefresh,
    this.onSendOnChain,
    this.displayData,
    this.waitingForFunds,
    this.readPaymentAnimations,
  });

  @override
  State<ArkExitsView> createState() => _ArkExitsViewState();
}

class _ArkExitsViewState extends State<ArkExitsView> {
  final _detailRefresh = GlobalKey<BullRefreshIndicatorState>();
  String? _selected;

  // Null until the preference is read: the details show meanwhile, so the
  // animation never flashes against a stored "off".
  bool? _animations;

  // The exit's details, shown in place of its payment animation.
  bool _showDetails = false;

  Future<void> _readAnimations() async {
    final read = widget.readPaymentAnimations;
    if (read == null) {
      _animations = true;
      return;
    }
    bool value;
    try {
      value = await read();
    } on Object {
      value = true;
    }
    if (mounted) setState(() => _animations = value);
  }

  @override
  void initState() {
    super.initState();
    unawaited(_readAnimations());
  }

  @override
  void didUpdateWidget(ArkExitsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.snapshot.account != widget.snapshot.account) {
      _selected = null;
    }
  }

  /// The detail view only opens for one exact, currently observed row.
  ArkExit? get _detail {
    final id = _selected;
    if (id == null) return null;
    final rows = _exits.where((e) => e.id == id).toList();
    return rows.length == 1 ? rows.single : null;
  }

  /// The exits as the user started them: VTXOs exited in one go are one
  /// exit, read as their least advanced member, with their total amount.
  List<ArkExit> get _exits => [for (final group in _groups) group.exit];

  /// How many VTXOs each shown exit holds, by its id.
  Map<String, int> get _counts => {
    for (final group in _groups) group.exit.id: group.count,
  };

  List<({ArkExit exit, int count})> get _groups {
    final starts = [
      for (final op in widget.snapshot.operations)
        if (op.kind == ArkOperationKind.emergencyExit &&
            op.actualIds.isNotEmpty)
          op,
    ];
    final members = <String, List<ArkExit>>{};
    for (final exit in _vtxoExits) {
      final start = starts.where((op) => op.actualIds.contains(exit.id));
      final key = start.isEmpty ? exit.id : start.first.id;
      (members[key] ??= []).add(exit);
    }
    return [
      for (final MapEntry(:key, :value) in members.entries)
        (
          exit: value.length == 1 ? value.single : _combine(key, value),
          count: value.length,
        ),
    ];
  }

  static const _progress = [
    ArkExitStatus.unknown,
    ArkExitStatus.pending,
    ArkExitStatus.claimable,
    ArkExitStatus.submitted,
    ArkExitStatus.claimed,
  ];

  /// One exit of several VTXOs: as far along as its slowest member that can
  /// still finish. A member that failed or vanished does not hold it back.
  static ArkExit _combine(String id, List<ArkExit> exits) {
    final live = exits.where((e) => _progress.contains(e.status)).toList();
    final status = live.isEmpty
        ? exits.first.status
        : live
              .map((e) => e.status)
              .reduce(
                (a, b) => _progress.indexOf(a) <= _progress.indexOf(b) ? a : b,
              );
    final heights = [for (final e in live) e.claimableHeight];
    return ArkExit(
      id: id,
      amount: Sats(exits.fold(BigInt.zero, (sum, e) => sum + e.amount.value)),
      status: status,
      // Claimable when the last of them is; unknown while any is unrolling.
      claimableHeight: heights.isEmpty || heights.contains(null)
          ? null
          : heights.nonNulls.reduce((a, b) => a > b ? a : b),
      claimTxid: exits.map((e) => e.claimTxid).nonNulls.firstOrNull,
    );
  }

  /// Each VTXO's exit as the user should read it. A claimable one whose
  /// claim the app already sent is Claiming, before Bark sees it confirm.
  List<ArkExit> get _vtxoExits => [
    for (final exit in widget.snapshot.exitDetails)
      if (exit.status == ArkExitStatus.claimable &&
          widget.snapshot.operations.any(
            (op) =>
                op.kind == ArkOperationKind.claim &&
                (op.status == ArkOperationStatus.admitted ||
                    op.status == ArkOperationStatus.pending ||
                    op.status == ArkOperationStatus.succeeded) &&
                op.actualIds.contains(exit.id),
          ))
        ArkExit(
          id: exit.id,
          amount: exit.amount,
          status: ArkExitStatus.submitted,
          claimableHeight: exit.claimableHeight,
          claimTxid: exit.claimTxid,
        )
      else
        exit,
    ..._claimed,
  ];

  /// Exits that finished: Bark forgets an exit once it is claimed, but the
  /// app keeps each claim it made, so they stay listed as history.
  List<ArkExit> get _claimed {
    final snapshot = widget.snapshot;
    final live = {for (final exit in snapshot.exitDetails) exit.id};
    return [
      for (final op in snapshot.operations.reversed)
        if (op.kind == ArkOperationKind.claim &&
            op.status == ArkOperationStatus.succeeded)
          if (op.claimRecovery case final recovery?)
            for (final id in op.actualIds)
              if (!live.contains(id))
                ArkExit(
                  id: id,
                  amount: switch (snapshot.vtxos.where((v) => v.id == id)) {
                    final found when found.isNotEmpty => found.first.amount,
                    // Only the claim's own total is known for this VTXO.
                    _ when op.actualIds.length == 1 => recovery.net,
                    _ => Sats.zero,
                  },
                  status: ArkExitStatus.claimed,
                  claimTxid: recovery.txid,
                ),
    ];
  }

  void _details(ArkAccountId account, String id) {
    if (!mounted ||
        widget.snapshot.account != account ||
        // A shown exit: one VTXO's, or a group's started together.
        !_exits.any((exit) => exit.id == id)) {
      return;
    }
    setState(() {
      _selected = id;
      _showDetails = false;
    });
  }

  void _closeDetails() {
    if (mounted) {
      setState(() {
        _selected = null;
        _showDetails = false;
      });
    }
  }

  // A stale wallet can only open review for an individually priced board.
  bool get _current =>
      widget.snapshot.tipHeight != null &&
      widget.snapshot.exits != ArkExitStatus.unknown &&
      widget.snapshot.exits != ArkExitStatus.failed &&
      (!widget.snapshot.stale || arkExitCandidates(widget.snapshot).isNotEmpty);
  void _review(ArkAccountId account) {
    if (!mounted || widget.snapshot.account != account || !_current) return;
    widget.onReviewExit();
  }

  void _refresh(ArkAccountId account) {
    final refresh = widget.onRefresh;
    if (mounted && widget.snapshot.account == account && refresh != null) {
      refresh();
    }
  }

  void _sendOnChain(ArkAccountId account) {
    final send = widget.onSendOnChain;
    if (mounted && widget.snapshot.account == account && send != null) send();
  }

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    final phase = detail == null ? null : arkExitAnimationPhase(detail.status);
    // The animation replaces the page only for an exit that has one, once
    // the preference is known to be on.
    final animated = detail != null && phase != null && _animations == true;
    final Widget body;
    if (animated) {
      final showingStatus = !_showDetails;
      if (showingStatus) _statusBuilt = true;
      body = IndexedStack(
        sizing: StackFit.expand,
        index: showingStatus ? 0 : 1,
        children: [
          // A hidden view must not tick: its scene stops animating.
          TickerMode(
            enabled: showingStatus,
            child: !_statusBuilt
                ? const SizedBox.shrink()
                : Column(
                    children: [
                      Expanded(
                        child: MediaQuery.removePadding(
                          context: context,
                          removeBottom: true,
                          child: _status(context, detail, phase),
                        ),
                      ),
                      BullActionBarSurface(
                        onScene: true,
                        child: BullActionStack(
                          primary: BullStackAction(
                            label: context.loc.exitViewDetails,
                            onPressed: () =>
                                setState(() => _showDetails = true),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
          TickerMode(
            enabled: !showingStatus,
            child: _exitDetails(context, detail, offerStatus: true),
          ),
        ],
      );
    } else {
      _statusBuilt = false;
      body = _page(context);
    }
    // The one back handler, for both views.
    return PopScope(
      canPop: detail == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeDetails();
      },
      child: body,
    );
  }

  bool _statusBuilt = false;

  Widget _status(BuildContext context, ArkExit exit, BullPaymentPhase phase) {
    final l10n = arkLocalizationsOf(context);
    final label = arkExitStatusLabel(l10n, exit.status);
    return BullPaymentTransition(
      network: BullPaymentNetwork.arkExit,
      phase: phase,
      progress: arkExitAnimationProgress(
        exit,
        steps: [
          l10n.exitProgressUnrolling,
          l10n.exitStepDelay,
          l10n.exitStatusClaimable,
          l10n.exitProgressClaimBroadcast,
          l10n.exitProgressConfirmed,
        ],
      ),
      status: label,
      statusTag: label,
      useStatusCaption: true,
      // Claimed VTXOs without individual observations contribute no known value.
      amount: exit.amount == Sats.zero
          ? null
          : BullAmount.statusHero(
              magnitude: exit.amount,
              sign: BullAmountSign.debit,
              fiatEquivalent: arkFiatText(
                context,
                exit.amount,
                widget.displayData?.price,
                approximate: true,
              ),
            ),
      explanation: _steps(context, exit)
          ?.where((step) => step.state == ArkExitStepState.current)
          .firstOrNull
          ?.detail,
      onBack: _closeDetails,
      onDone: () {},
    );
  }

  Widget _page(BuildContext context) {
    final l10n = arkLocalizationsOf(context);
    final account = widget.snapshot.account;
    final detail = _detail;
    final snapshot = widget.snapshot;
    if (detail != null) return _exitDetails(context, detail);
    return ArkExitsPage(
      data: ArkExitsData(
        online: !snapshot.stale && snapshot.serverInfo != null,
        empty: _exits.isEmpty && snapshot.exits == ArkExitStatus.none,
        available: _current,
        notes: [
          if (snapshot.stale) l10n.stale,
          if (snapshot.recovery != ArkRecoveryStatus.complete) l10n.recovery,
        ],
        waiting: switch (widget.waitingForFunds) {
          final amount? => l10n.exitWaitingForFunds(
            formatArkSats(context, amount),
          ),
          null => null,
        },
        rows: [
          for (final exit in _exits)
            _row(context, l10n, exit, count: _counts[exit.id] ?? 1),
        ],
      ),
      copy: ArkExitsCopy(
        startEmergencyExit: l10n.startEmergencyExit,
        exits: l10n.exits,
        exitListTitle: l10n.exitListTitle,
        noEmergencyExits: l10n.noEmergencyExits,
        noEmergencyExitsBody: l10n.noEmergencyExitsBody,
        emergencyOnlyTitle: l10n.emergencyOnlyTitle,
        emergencyOnlyBody: l10n.emergencyOnlyBody,
        emergencySendInstead: l10n.emergencySendInstead,
        exitServerOnline: l10n.exitServerOnline,
        exitServerOffline: l10n.exitServerOffline,
        exitSendOnChain: l10n.exitSendOnChain,
        exitDone: l10n.exitDone,
        claimTxid: l10n.claimTxid,
        copied: l10n.copied,
        steps: ArkExitStepsCopy(
          exitStepDoneSemantics: l10n.exitStepDoneSemantics,
          exitStepCurrentSemantics: l10n.exitStepCurrentSemantics,
          exitStepUpcomingSemantics: l10n.exitStepUpcomingSemantics,
        ),
      ),
      detail: null,
      onBack: () => Navigator.pop(context),
      onNewExit: () => _review(account),
      onRefresh: () async => _refresh(account),
      onDetails: (id) => _details(account, id),
      onSendOnChain: widget.onSendOnChain == null
          ? null
          : () => _sendOnChain(account),
    );
  }

  Widget _exitDetails(
    BuildContext context,
    ArkExit exit, {
    bool offerStatus = false,
  }) {
    final loc = context.loc;
    final steps = _steps(context, exit);
    final current = offerStatus
        ? steps
              ?.where((step) => step.state == ArkExitStepState.current)
              .firstOrNull
              ?.detail
        : null;
    final explanations = [
      if (steps != null && offerStatus) loc.exitStepStartedDetail,
      ?current,
      if (exit.status == ArkExitStatus.failed) loc.exitDetailFailed,
      if (exit.status == ArkExitStatus.unknown) loc.exitDetailUnknown,
      if (widget.snapshot.stale) loc.stale,
      if (widget.waitingForFunds case final amount?
          when exit.status == ArkExitStatus.pending)
        loc.exitWaitingForFunds(formatArkSats(context, amount)),
    ];
    final amount = exit.amount == Sats.zero
        ? null
        : Padding(
            padding: const EdgeInsets.only(bottom: BullSpacing.lg),
            child: ArkDetailsAmount(
              amount: exit.amount,
              sign: BullAmountSign.debit,
            ),
          );
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BullDetailsTable(
          framed: false,
          items: [
            if (exit.claimTxid case final txid? when txid.isNotEmpty)
              BullDetailsTableItem(
                label: loc.claimTxid,
                mutedLabel: true,
                displayWidget: BullTextLink(
                  text: bullShortIdentifier(txid),
                  textAlign: TextAlign.end,
                  onTap: () => BullBottomSheet.show<void>(
                    context: context,
                    child: BullIdentifierSheet(
                      title: loc.claimTxid,
                      value: txid,
                      copyLabel: loc.copy,
                      copiedMessage: loc.copied,
                      splitTransactionId: true,
                    ),
                  ),
                ),
              ),
            if (exit.status != ArkExitStatus.unknown)
              BullDetailsTableItem(
                label: loc.movementStatus,
                mutedLabel: true,
                displayValue: arkExitStatusLabel(loc, exit.status),
              ),
          ],
        ),
        if (explanations.isNotEmpty) ...[
          const Gap(BullSpacing.md),
          BullNotice(
            body: explanations.join('\n\n'),
            tone: exit.status == ArkExitStatus.failed
                ? BullNoticeTone.error
                : BullNoticeTone.warning,
            tinted: true,
          ),
        ],
        if (!offerStatus && steps != null) ...[
          const Gap(BullSpacing.md),
          ArkExitSteps(
            steps: steps,
            copy: ArkExitStepsCopy(
              exitStepDoneSemantics: loc.exitStepDoneSemantics,
              exitStepCurrentSemantics: loc.exitStepCurrentSemantics,
              exitStepUpcomingSemantics: loc.exitStepUpcomingSemantics,
            ),
          ),
        ],
      ],
    );
    final canRefresh = widget.onRefresh != null;
    final account = widget.snapshot.account;
    return BullPageShell(
      title: loc.exits,
      onBack: _closeDetails,
      onAction: canRefresh
          ? () => _detailRefresh.currentState?.requestRefresh()
          : null,
      actionIcon: canRefresh ? Icons.refresh : null,
      actionTooltip: canRefresh ? loc.refresh : null,
      scrollable: !canRefresh,
      applyHorizontalPadding: !canRefresh,
      body: canRefresh
          ? BullPullableBody(
              indicatorKey: _detailRefresh,
              onRefresh: () async => _refresh(account),
              slowPlane: amount == null
                  ? null
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(
                        BullSpacing.page,
                        BullSpacing.xs,
                        BullSpacing.page,
                        0,
                      ),
                      child: amount,
                    ),
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      BullSpacing.page,
                      amount == null ? BullSpacing.xs : 0,
                      BullSpacing.page,
                      BullSpacing.xs,
                    ),
                    child: details,
                  ),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [?amount, details],
            ),
      footer: BullActionStack(
        primary: BullStackAction(label: loc.exitDone, onPressed: _closeDetails),
        secondary: [
          if (offerStatus)
            BullStackAction(
              label: loc.exitViewStatus,
              onPressed: () => setState(() => _showDetails = false),
            ),
        ],
      ),
    );
  }

  /// Stages derived only from the observed status and heights. Unknown and
  /// failed exits get no invented stage.
  List<ArkExitStep>? _steps(BuildContext context, ArkExit exit) {
    final l10n = arkLocalizationsOf(context);
    final status = exit.status;
    if (status == ArkExitStatus.unknown ||
        status == ArkExitStatus.failed ||
        status == ArkExitStatus.none) {
      return null;
    }
    final pending = status == ArkExitStatus.pending;
    final height = exit.claimableHeight;
    // Bark knows the claimable height only once every exit transaction has
    // confirmed: a pending exit with one is waiting out its delay.
    final unrolling = pending && height == null;
    final delaying = pending && height != null;
    final tip = widget.snapshot.tipHeight;
    final delayDetail = !pending
        ? l10n.exitStepDelayDone
        : height == null
        ? l10n.exitStepDelayUnknown
        : tip != null && height > tip && !widget.snapshot.stale
        ? l10n.exitStepDelayBlocksLeft(height - tip)
        : l10n.exitStepDelayWaiting;
    return [
      ArkExitStep(
        title: l10n.exitStepStarted,
        detail: l10n.exitStepStartedDetail,
        state: ArkExitStepState.done,
      ),
      ArkExitStep(
        title: l10n.exitStepUnrolling,
        detail: unrolling
            ? l10n.exitStepUnrollingPending
            : l10n.exitStepUnrollingDone,
        state: unrolling ? ArkExitStepState.current : ArkExitStepState.done,
      ),
      ArkExitStep(
        title: l10n.exitStepDelay,
        detail: delayDetail,
        state: switch ((unrolling, delaying)) {
          (true, _) => ArkExitStepState.upcoming,
          (_, true) => ArkExitStepState.current,
          _ => ArkExitStepState.done,
        },
      ),
      ArkExitStep(
        title: l10n.exitStepClaim,
        detail: switch (status) {
          ArkExitStatus.claimable => l10n.exitStepClaimReady,
          ArkExitStatus.submitted => l10n.exitStepClaimSubmitted,
          ArkExitStatus.claimed => l10n.exitStepClaimed,
          _ => l10n.exitStepClaimUpcoming,
        },
        state: switch (status) {
          ArkExitStatus.claimed => ArkExitStepState.done,
          ArkExitStatus.claimable ||
          ArkExitStatus.submitted => ArkExitStepState.current,
          _ => ArkExitStepState.upcoming,
        },
      ),
    ];
  }
}

String arkExitStatusLabel(ArkLocalizations l10n, ArkExitStatus status) =>
    switch (status) {
      ArkExitStatus.unknown => l10n.exitStatusUnknown,
      ArkExitStatus.none => l10n.exitStatusNone,
      ArkExitStatus.pending => l10n.exitStatusPending,
      ArkExitStatus.claimable => l10n.exitStatusClaimable,
      ArkExitStatus.submitted => l10n.exitStatusSubmitted,
      ArkExitStatus.claimed => l10n.exitStatusClaimed,
      ArkExitStatus.failed => l10n.exitStatusFailed,
    };

ArkExitRowData _row(
  BuildContext context,
  ArkLocalizations l10n,
  ArkExit exit, {
  int count = 1,
}) {
  final amount = formatArkObservedSats(context, exit.amount);
  final status = arkExitStatusLabel(l10n, exit.status);
  return ArkExitRowData(
    id: exit.id,
    amount: amount,
    status: status,
    semantics: l10n.exitRowSemantics(amount, status),
    countLabel: l10n.exitVtxoCount(count),
    tone: _tone(exit.status),
  );
}

ArkExitTone _tone(ArkExitStatus status) => switch (status) {
  ArkExitStatus.failed => ArkExitTone.failed,
  ArkExitStatus.pending ||
  ArkExitStatus.claimable ||
  ArkExitStatus.submitted => ArkExitTone.warning,
  _ => ArkExitTone.neutral,
};

import 'dart:async';

import 'package:ark/ark.dart';
import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show IndexedStack, StackFit, TickerMode;
import 'package:primitives/primitives.dart';

import '../ark_amount.dart';
import '../ark_exit_animation_policy.dart';
import '../ark_exit_online_sheet.dart';
import '../ark_exit_facts.dart';
import '../ark_exit_fees_sheet.dart';
import '../domain/ark_display_data_port.dart';
import '../domain/ark_exit_candidates.dart';
import '../domain/ark_exit_groups.dart';
import '../domain/ark_failure.dart';
import '../presentation/ark_exit_l10n.dart';

/// Observation and navigation only. Foreground reviews recheck spending rules.
class ArkExitsView extends StatefulWidget {
  final ArkSnapshot snapshot;

  /// The exit to open on, by its id in [arkExitGroups].
  final String? initialExit;
  final VoidCallback onReviewExit;
  final VoidCallback? onRefresh;
  final VoidCallback? onSendOnChain;
  final ArkDisplayData? displayData;

  /// How much the Secure Bitcoin wallet must receive before started exits
  /// can pay their next fees; null when they are not waiting for it.
  final Sats? waitingForFunds;

  /// The fees started exits wait for the user to accept; null when they do
  /// not wait for it.
  final ArkExitFees? feesToApprove;

  /// What the exits under way were last seen to cost.
  final ArkExitFees? fees;

  /// Accepts this total as the fees of the started exits.
  final Future<Result<void, ArkFailure>> Function(Sats total)? onApproveFees;

  /// Whether the last attempt to refresh failed.
  final bool unreached;

  /// Whether started exits repeatedly failed to continue.
  final bool stuck;

  /// Reviews a renewal of these VTXOs; not offered when null.
  final Future<bool> Function(List<String> ids)? onRenew;

  /// Whether payment animations are on. Null: always on.
  final Future<bool> Function()? readPaymentAnimations;

  const ArkExitsView({
    super.key,
    required this.snapshot,
    this.initialExit,
    required this.onReviewExit,
    this.onRefresh,
    this.onSendOnChain,
    this.onRenew,
    this.displayData,
    this.waitingForFunds,
    this.feesToApprove,
    this.fees,
    this.onApproveFees,
    this.stuck = false,
    this.unreached = false,
    this.readPaymentAnimations,
  });

  @override
  State<ArkExitsView> createState() => _ArkExitsViewState();
}

class _ArkExitsViewState extends State<ArkExitsView> {
  late String? _selected = widget.initialExit;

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
    // Whether the server answers decides if an exit is needed: ask it now rather than show what is out of date.
    if (widget.snapshot.stale) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onRefresh?.call();
      });
    }
    // Opened on an exit that waits for the user to accept new fees: ask at once.
    if (widget.initialExit != null && widget.feesToApprove != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _reviewFees(widget.snapshot.account);
      });
    }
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
    for (final group in _groups) group.exit.id: group.vtxos.length,
  };

  List<ArkExitGroup> get _groups => arkExitGroups(widget.snapshot);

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

  /// The page was opened on this exit, from Activity or the home card: Back
  /// returns there rather than to the list of exits.
  bool get _leavesOnBack =>
      widget.initialExit != null && _selected == widget.initialExit;

  void _closeDetails() {
    if (!mounted) return;
    if (_leavesOnBack) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _selected = null;
      _showDetails = false;
    });
  }

  // A stale wallet can only open review for an individually priced board.
  bool get _current =>
      widget.snapshot.tipHeight != null &&
      widget.snapshot.exits != ArkExitStatus.unknown &&
      widget.snapshot.exits != ArkExitStatus.failed &&
      (!widget.snapshot.stale || arkExitCandidates(widget.snapshot).isNotEmpty);

  bool get _online =>
      !widget.snapshot.stale && widget.snapshot.serverInfo != null;

  /// The VTXOs a renewal would combine, when one can start now.
  List<String> get _renewable {
    final snapshot = widget.snapshot;
    if (widget.onRenew == null ||
        !snapshot.vtxoInventoryComplete ||
        snapshot.renewal == ArkRenewalStatus.delegated) {
      return const [];
    }
    return [for (final vtxo in arkExitCandidates(snapshot)) vtxo.id];
  }

  bool _mayReview(ArkAccountId account) =>
      mounted && widget.snapshot.account == account && _current;

  Future<void> _review(ArkAccountId account) async {
    if (!_mayReview(account)) return;
    if (_online) {
      final choice = await ArkExitOnlineSheet.show(
        context,
        canRenew: _renewable.length > 1,
      );
      if (choice == null || !_mayReview(account)) return;
      if (choice == ArkExitOnlineChoice.renew) {
        final ids = _renewable;
        if (ids.length > 1) await widget.onRenew?.call(ids);
        return;
      }
    }
    widget.onReviewExit();
  }

  void _refresh(ArkAccountId account) {
    final refresh = widget.onRefresh;
    if (mounted && widget.snapshot.account == account && refresh != null) {
      refresh();
    }
  }

  void _reviewFees(ArkAccountId account) {
    final fees = widget.feesToApprove, approve = widget.onApproveFees;
    final snapshot = widget.snapshot;
    if (!mounted ||
        snapshot.account != account ||
        fees == null ||
        approve == null) {
      return;
    }
    final pending = [
      for (final exit in snapshot.exitDetails)
        if (exit.status == ArkExitStatus.pending) exit,
    ];
    final ids = {for (final exit in pending) exit.id};
    final expiries = [
      for (final vtxo in snapshot.vtxos)
        if (ids.contains(vtxo.id)) vtxo.expiryHeight,
    ];
    final tip = snapshot.tipHeight;
    unawaited(
      ArkExitFeesSheet.show(
        context,
        fees: fees,
        exiting: Sats(
          pending.fold(BigInt.zero, (sum, exit) => sum + exit.amount.value),
        ),
        blocksLeft: tip == null || expiries.isEmpty
            ? null
            : expiries.reduce((a, b) => a < b ? a : b) - tip,
        onApprove: () => approve(fees.total),
      ),
    );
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
      canPop: detail == null || _leavesOnBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeDetails();
      },
      child: body,
    );
  }

  bool _statusBuilt = false;

  Widget _status(BuildContext context, ArkExit exit, BullPaymentPhase phase) {
    final l10n = arkLocalizationsOf(context);
    final left = _delayBlocksLeft(exit);
    final now = arkExitNow(
      l10n,
      exit,
      delayBlocksLeft: left,
      hold: _hold,
      missing: widget.waitingForFunds,
      formatSats: (sats) => formatArkObservedSats(context, sats),
    );
    return BullPaymentTransition(
      network: BullPaymentNetwork.arkExit,
      phase: phase,
      progress: arkExitAnimationProgress(
        exit,
        delayBlocksLeft: left,
        steps: arkExitSteps(l10n, exit, delayBlocksLeft: left),
      ),
      status: now?.title ?? arkExitStatusLabel(l10n, exit.status),
      statusLine: now?.line,
      useStatusCaption: true,
      // Claimed VTXOs without individual observations contribute no known value.
      amount: exit.amount == Sats.zero
          ? null
          : BullAmount.statusHero(
              magnitude: exit.amount,
              sign: BullAmountSign.none,
              fiatEquivalent: arkFiatText(
                context,
                exit.amount,
                widget.displayData?.price,
                approximate: true,
              ),
            ),
      explanation: now?.text,
      onBack: _closeDetails,
      onDone: () {},
    );
  }

  Widget _page(BuildContext context) {
    final account = widget.snapshot.account;
    final detail = _detail;
    final snapshot = widget.snapshot;
    if (detail != null) return _exitDetails(context, detail);
    return ArkExitsPage(
      data: ArkExitsData(
        online: _online
            ? true
            : widget.unreached
            ? false
            : null,
        empty: _exits.isEmpty && snapshot.exits == ArkExitStatus.none,
        available: _current,
        hidden: !arkAmountsVisible(context),
        stale: snapshot.stale,
        recovery: snapshot.recovery != ArkRecoveryStatus.complete,
        waitingSats: widget.waitingForFunds?.value,
        feesTooHigh: widget.feesToApprove != null,
        stuck: widget.stuck,
        rows: [
          for (final exit in _exits)
            _row(context, exit, count: _counts[exit.id] ?? 1),
        ],
      ),
      detail: null,
      onBack: () => Navigator.pop(context),
      onNewExit: () => unawaited(_review(account)),
      onRefresh: () async => _refresh(account),
      onDetails: (id) => _details(account, id),
      onSendOnChain: widget.onSendOnChain == null
          ? null
          : () => _sendOnChain(account),
      onReviewFees: () => _reviewFees(account),
    );
  }

  Widget _exitDetails(
    BuildContext context,
    ArkExit exit, {
    bool offerStatus = false,
  }) {
    final account = widget.snapshot.account;
    final height = exit.claimableHeight;
    final delayBlocksLeft = _delayBlocksLeft(exit);
    return ArkExitDetailsPage(
      sats: exit.amount == Sats.zero ? null : exit.amount.value,
      hidden: !arkAmountsVisible(context),
      claimTxid: exit.claimTxid,
      status: _displayStatus(exit.status),
      hasClaimableHeight: height != null,
      delayBlocksLeft: delayBlocksLeft,
      showSteps: !offerStatus,
      stale: widget.snapshot.stale,
      waitingSats: widget.waitingForFunds?.value,
      feesTooHigh: widget.feesToApprove != null,
      stuck: widget.stuck,
      offerStatus: offerStatus,
      facts: arkExitFacts(
        context,
        snapshot: widget.snapshot,
        group: _groups.firstWhere((group) => group.exit.id == exit.id),
        // These are totals over every exit under way.
        fees:
            _groups
                    .where((g) => g.exit.status == ArkExitStatus.pending)
                    .length ==
                1
            ? widget.fees
            : null,
        delayBlocksLeft: delayBlocksLeft,
      ),
      onStatus: offerStatus ? () => setState(() => _showDetails = false) : null,
      onBack: _closeDetails,
      onRefresh: widget.onRefresh == null
          ? null
          : () async => _refresh(account),
    );
  }

  /// Blocks left of the delay, known only while the observation is fresh.
  int? _delayBlocksLeft(ArkExit exit) {
    final height = exit.claimableHeight;
    final tip = widget.snapshot.tipHeight;
    return height != null &&
            tip != null &&
            height > tip &&
            !widget.snapshot.stale
        ? height - tip
        : null;
  }

  ArkExitHold? get _hold => widget.feesToApprove != null
      ? ArkExitHold.fees
      : widget.waitingForFunds != null
      ? ArkExitHold.funds
      : widget.stuck
      ? ArkExitHold.stuck
      : null;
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
      ArkExitStatus.canceled => l10n.exitStatusCanceled,
    };

ArkExitDisplayStatus _displayStatus(ArkExitStatus status) => switch (status) {
  ArkExitStatus.unknown => ArkExitDisplayStatus.unknown,
  ArkExitStatus.none => ArkExitDisplayStatus.none,
  ArkExitStatus.pending => ArkExitDisplayStatus.pending,
  ArkExitStatus.claimable => ArkExitDisplayStatus.claimable,
  ArkExitStatus.submitted => ArkExitDisplayStatus.submitted,
  ArkExitStatus.claimed => ArkExitDisplayStatus.claimed,
  ArkExitStatus.failed => ArkExitDisplayStatus.failed,
  ArkExitStatus.canceled => ArkExitDisplayStatus.canceled,
};

ArkExitRowData _row(BuildContext context, ArkExit exit, {int count = 1}) {
  return ArkExitRowData(
    id: exit.id,
    sats: exit.amount.value,
    status: _displayStatus(exit.status),
    vtxoCount: count,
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

import 'dart:async';

import 'package:address_view/address_view.dart' show AddressIdentifierSheet;
import 'package:ark/ark.dart';
import 'package:ark_pages/ark_pages.dart';
import 'package:bull_pricer/bull_pricer.dart' show BitcoinPrice;
import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart' show Sats;

import '../ark_amount.dart';

/// How a VTXO reads on this screen. [other] covers states the snapshot cannot
/// place on the expiry timeline (spent, exited, unknown, or no current tip).
enum _VtxoKind { active, expiring, expired, locked, other }

class ArkVtxosView extends StatefulWidget {
  final ArkSnapshot snapshot;

  /// The account's renewal threshold, which marks a VTXO as expiring.
  final int renewalThresholdBlocks;

  /// Reviews a renewal of the ids; true once one started (or may have).
  final Future<bool> Function(List<String> ids) onRenew;

  /// Opens boarding from the empty state; the link is hidden when null.
  final VoidCallback? onBoard;

  /// Reads the account again.
  final Future<void> Function() onRefresh;
  final BitcoinPrice? price;
  const ArkVtxosView({
    super.key,
    required this.snapshot,
    required this.renewalThresholdBlocks,
    required this.onRenew,
    required this.onRefresh,
    this.onBoard,
    this.price,
  });

  @override
  State<ArkVtxosView> createState() => _ArkVtxosViewState();
}

class _ArkVtxosViewState extends State<ArkVtxosView> {
  ArkVtxoFilterKind _filter = ArkVtxoFilterKind.all;
  String? _detailsId;

  /// The inventory can be trusted: fresh, complete, recovered, with a tip.
  bool _observed(ArkSnapshot snapshot) =>
      !snapshot.stale &&
      snapshot.vtxoInventoryComplete &&
      snapshot.tipHeight != null &&
      snapshot.recovery == ArkRecoveryStatus.complete;

  /// Observed, and no renewal already under way: VTXOs may be renewed.
  bool _current(ArkSnapshot snapshot) =>
      _observed(snapshot) && snapshot.renewal != ArkRenewalStatus.delegated;

  Set<String> _eligible(ArkSnapshot snapshot) {
    final tip = snapshot.tipHeight;
    if (!_current(snapshot) || tip == null) return {};
    return {
      for (final v in snapshot.vtxos)
        if (v.eligibleAt(tip)) v.id,
    };
  }

  ArkVtxo? _uniqueVtxo(String? id) {
    if (id == null) return null;
    final matches = widget.snapshot.vtxos.where((v) => v.id == id);
    return matches.length == 1 ? matches.single : null;
  }

  @override
  void didUpdateWidget(ArkVtxosView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.snapshot.account != widget.snapshot.account) {
      _detailsId = null;
      _filter = ArkVtxoFilterKind.all;
    }
    if (_uniqueVtxo(_detailsId) == null) _detailsId = null;
  }

  void _openDetails(ArkAccountId account, String id) {
    if (widget.snapshot.account != account || _uniqueVtxo(id) == null) return;
    setState(() => _detailsId = id);
  }

  void _closeDetails() => setState(() => _detailsId = null);

  /// A started renewal returns to all the VTXOs, where this one now reads
  /// Renewing.
  Future<void> _renew(ArkAccountId account, String id) async {
    if (widget.snapshot.account != account ||
        _detailsId != id ||
        !_eligible(widget.snapshot).contains(id)) {
      return;
    }
    final started = await widget.onRenew(List.unmodifiable([id]));
    if (started && mounted && _detailsId == id) _closeDetails();
  }

  /// Blocks until expiry, or null when no fresh tip makes it knowable.
  int? _blocksLeft(ArkVtxo vtxo) {
    final tip = widget.snapshot.tipHeight;
    if (widget.snapshot.stale || tip == null) return null;
    return vtxo.expiryHeight - tip;
  }

  /// A renewal the user started for [vtxo] is under way: it is joining a
  /// round, or a renewal operation spending it has not settled yet.
  bool _renewing(ArkVtxo vtxo) =>
      vtxo.pendingRound ||
      widget.snapshot.operations.any(
        (op) =>
            op.kind == ArkOperationKind.renewal &&
            (op.status == ArkOperationStatus.admitted ||
                op.status == ArkOperationStatus.pending) &&
            op.actualIds.contains(vtxo.id),
      );

  _VtxoKind _kind(ArkVtxo vtxo) {
    // A VTXO being renewed cannot be used until the renewal ends.
    if (_renewing(vtxo) ||
        vtxo.state == ArkVtxoState.locked ||
        (vtxo.state == ArkVtxoState.spendable && vtxo.pendingRound)) {
      return _VtxoKind.locked;
    }
    final tip = widget.snapshot.tipHeight;
    if (vtxo.state != ArkVtxoState.spendable ||
        widget.snapshot.stale ||
        tip == null) {
      return _VtxoKind.other;
    }
    if (vtxo.expiryHeight <= tip) return _VtxoKind.expired;
    // One whose refresh is scheduled renews by itself.
    if ((vtxo.refreshMissed ||
            widget.snapshot.renewal == ArkRenewalStatus.due) &&
        vtxo.renewalDueAt(tip, widget.renewalThresholdBlocks)) {
      return _VtxoKind.expiring;
    }
    return _VtxoKind.active;
  }

  /// Spent and exited VTXOs are history, not holdings, and one under an
  /// emergency exit is followed there: the list never shows them.
  List<ArkVtxo> _shown(ArkSnapshot snapshot) {
    final exiting = {for (final exit in snapshot.exitDetails) exit.id};
    return snapshot.vtxos
        .where(
          (v) =>
              v.state != ArkVtxoState.spent &&
              v.state != ArkVtxoState.exited &&
              // A Board released unsigned can never be funded: not money.
              v.state != ArkVtxoState.abandonedBoard &&
              !exiting.contains(v.id),
        )
        .toList();
  }

  bool _matches(ArkVtxo vtxo, ArkVtxoFilterKind filter) => switch (filter) {
    ArkVtxoFilterKind.all => true,
    ArkVtxoFilterKind.active => _kind(vtxo) == _VtxoKind.active,
    ArkVtxoFilterKind.expiring => _kind(vtxo) == _VtxoKind.expiring,
    ArkVtxoFilterKind.expired => _kind(vtxo) == _VtxoKind.expired,
    ArkVtxoFilterKind.locked => _kind(vtxo) == _VtxoKind.locked,
  };

  ArkVtxoStateKind _stateKind(ArkVtxo vtxo) => switch (vtxo.state) {
    ArkVtxoState.spendable => ArkVtxoStateKind.spendable,
    ArkVtxoState.locked => ArkVtxoStateKind.locked,
    ArkVtxoState.spent => ArkVtxoStateKind.spent,
    ArkVtxoState.exited => ArkVtxoStateKind.exited,
    ArkVtxoState.unknown => ArkVtxoStateKind.unknown,
    ArkVtxoState.abandonedBoard => ArkVtxoStateKind.abandonedBoard,
  };

  /// When the movement that produced [vtxo] happened. Funds recovered from
  /// the server have no local history, so their creation time is unknown.
  DateTime? _createdAt(ArkSnapshot snapshot, ArkVtxo vtxo) => snapshot.movements
      .where((m) => m.outputVtxoIds.contains(vtxo.id))
      .map((m) => m.createdAt)
      .nonNulls
      .firstOrNull;

  /// What limits the data shown, as a quiet grey line: never a bare
  /// "Unavailable", and nothing while a renewal is simply under way.
  ArkVtxoWarningKind? _warning(ArkSnapshot snapshot) {
    return snapshot.stale
        ? ArkVtxoWarningKind.stale
        : snapshot.recovery != ArkRecoveryStatus.complete
        ? ArkVtxoWarningKind.recovery
        : !_observed(snapshot)
        ? ArkVtxoWarningKind.incomplete
        : null;
  }

  Widget _details(ArkVtxo vtxo) {
    final snapshot = widget.snapshot;
    final kind = _kind(vtxo);
    final blocks = _blocksLeft(vtxo);
    final eligible = _eligible(snapshot).contains(vtxo.id);
    final renewing = _renewing(vtxo);
    final canRenew =
        (kind == _VtxoKind.active || kind == _VtxoKind.expiring) && !renewing;
    final account = snapshot.account;
    final created = _createdAt(snapshot, vtxo);
    final anchor = vtxo.anchor;
    final anchorSeparator = anchor?.lastIndexOf(':') ?? -1;
    final anchorTransaction = anchor != null && anchorSeparator > 0
        ? anchor.substring(0, anchorSeparator)
        : null;
    final onAnchorExplorer = anchorTransaction == null
        ? null
        : AddressIdentifierSheet.transactionExplorerAction(
            context,
            transactionId: anchorTransaction,
            network: account.network,
            failureMessage: context.loc.unavailable,
          );
    return ArkVtxoDetailsPage(
      data: ArkVtxoDetailsData(
        id: vtxo.id,
        anchor: vtxo.anchor,
        sats: vtxo.amount.value,
        hidden: !arkAmountsVisible(context),
        tone: switch (kind) {
          _VtxoKind.active => ArkVtxoDetailTone.active,
          _VtxoKind.expiring => ArkVtxoDetailTone.expiring,
          _VtxoKind.expired => ArkVtxoDetailTone.expired,
          _VtxoKind.locked => ArkVtxoDetailTone.locked,
          _VtxoKind.other => ArkVtxoDetailTone.other,
        },
        state: _stateKind(vtxo),
        renewing: renewing,
        expiryHeight: vtxo.expiryHeight,
        blocksLeft: blocks,
        renewalThresholdBlocks: widget.renewalThresholdBlocks,
        createdAt: created,
        warning: _warning(snapshot),
        canRenew: canRenew,
        refreshMissed: vtxo.refreshMissed,
        cosigners: switch (vtxo.cosigners) {
          ArkCosignerVerdict.awaiting => ArkVtxoCosigners.awaiting,
          ArkCosignerVerdict.met => ArkVtxoCosigners.met,
          ArkCosignerVerdict.unmet => ArkVtxoCosigners.unmet,
          ArkCosignerVerdict.invalid => ArkVtxoCosigners.invalid,
          null => null,
        },
        onShareId: AddressIdentifierSheet.shareAction(
          context,
          address: vtxo.id,
          failureMessage: context.loc.unavailable,
        ),
        onShareAnchor: switch (anchor) {
          final value? => AddressIdentifierSheet.shareAction(
            context,
            address: value,
            failureMessage: context.loc.unavailable,
          ),
          null => null,
        },
        onAnchorExplorer: onAnchorExplorer,
      ),
      onBack: _closeDetails,
      onRenew: eligible ? () => unawaited(_renew(account, vtxo.id)) : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = widget.snapshot;
    final details = _uniqueVtxo(_detailsId);
    final shown = _shown(snapshot);
    final values = shown.where((v) => _matches(v, _filter)).toList()
      ..sort((a, b) => a.expiryHeight.compareTo(b.expiryHeight));
    final live = _shown(snapshot).where(
      (v) => const {
        _VtxoKind.active,
        _VtxoKind.expiring,
        _VtxoKind.locked,
      }.contains(_kind(v)),
    );
    // An unknown-state VTXO makes the total unknowable, not smaller.
    final knowable =
        _observed(snapshot) &&
        !snapshot.vtxos.any((v) => v.state == ArkVtxoState.unknown);
    final total = live.fold<BigInt>(BigInt.zero, (s, v) => s + v.amount.value);
    final next = live
        .where((v) => _kind(v) != _VtxoKind.locked)
        .map(_blocksLeft)
        .whereType<int>()
        .fold<int?>(null, (min, b) => min == null || b < min ? b : min);
    ArkVtxoRowData row(ArkVtxo vtxo) {
      return ArkVtxoRowData(
        id: vtxo.id,
        sats: vtxo.amount.value,
        tone: switch (_kind(vtxo)) {
          _VtxoKind.expiring => ArkVtxoTone.expiring,
          _VtxoKind.expired => ArkVtxoTone.expired,
          _VtxoKind.locked => ArkVtxoTone.locked,
          _VtxoKind.other => ArkVtxoTone.other,
          _VtxoKind.active => ArkVtxoTone.normal,
        },
        blocksLeft: _blocksLeft(vtxo),
        state: _stateKind(vtxo),
        fiat: arkFiat(context, vtxo.amount, widget.price),
      );
    }

    final filters = [
      for (final filter in ArkVtxoFilterKind.values)
        ArkVtxoFilterData(
          kind: filter,
          count: shown.where((v) => _matches(v, filter)).length,
          selected: _filter == filter,
        ),
    ];

    return PopScope<Object?>(
      canPop: details == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeDetails();
      },
      child: ArkVtxosPage(
        data: ArkVtxosData(
          hidden: !arkAmountsVisible(context),
          warning: _warning(snapshot),
          isEmpty: shown.isEmpty && _observed(snapshot),
          activeFilter: _filter,
          filters: filters,
          summary: shown.isEmpty
              ? null
              : ArkVtxoSummaryData(
                  totalSats: knowable ? total : null,
                  liveCount: knowable ? live.length : null,
                  nextExpiryBlocks: knowable ? next : null,
                  fiat: knowable
                      ? arkFiat(context, Sats(total), widget.price)
                      : null,
                ),
          rows: values.map(row).toList(),
        ),
        details: details == null ? null : _details(details),
        onBack: () => Navigator.maybePop(context),
        onBoard: widget.onBoard,
        onOpenFilters: () => ArkVtxosFilterSheet.show(
          context,
          filters: filters,
          onSelected: (index) =>
              setState(() => _filter = ArkVtxoFilterKind.values[index]),
        ),
        onOpen: (id) => _openDetails(snapshot.account, id),
        onRefresh: widget.onRefresh,
      ),
    );
  }
}

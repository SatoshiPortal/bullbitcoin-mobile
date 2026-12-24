import 'dart:async';

import 'package:address_view/address_view.dart' show AddressIdentifierSheet;
import 'package:ark/ark.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:ark_pages/ark_pages.dart'
    show
        ArkVtxoDetailRowData,
        ArkVtxoDetailTone,
        ArkVtxoDetailsCopy,
        ArkVtxoDetailsData,
        ArkVtxoDetailsPage,
        ArkVtxoFilterData,
        ArkVtxoRowData,
        ArkVtxoSummaryData,
        ArkVtxoTone,
        ArkVtxosCopy,
        ArkVtxosData,
        ArkVtxosFilterSheet,
        ArkVtxosPage;
import 'package:intl/intl.dart';
import 'package:primitives/primitives.dart' show Sats;

import '../../generated/l10n/ark_localizations.dart';
import '../presentation/ark_l10n.dart';
import '../ark_amount.dart';

enum _VtxoFilter { all, active, expiring, expired, locked }

/// How a VTXO reads on this screen. [other] covers states the snapshot cannot
/// place on the expiry timeline (spent, exited, unknown, or no current tip).
enum _VtxoKind { active, expiring, expired, locked, other }

/// Mainnet target spacing; the estimates it feeds are always shown with `~`.
const _blocksPerHour = 6;
const _blocksPerDay = 144;

class ArkVtxosView extends StatefulWidget {
  final ArkSnapshot snapshot;

  /// The account's renewal threshold, which marks a VTXO as expiring.
  final int renewalThresholdBlocks;

  /// Reviews a renewal of the ids; true once one started (or may have).
  final Future<bool> Function(List<String> ids) onRenew;

  /// Opens boarding from the empty state; the link is hidden when null.
  final VoidCallback? onBoard;
  const ArkVtxosView({
    super.key,
    required this.snapshot,
    required this.renewalThresholdBlocks,
    required this.onRenew,
    this.onBoard,
  });

  @override
  State<ArkVtxosView> createState() => _ArkVtxosViewState();
}

class _ArkVtxosViewState extends State<ArkVtxosView> {
  _VtxoFilter _filter = _VtxoFilter.all;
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
      _filter = _VtxoFilter.all;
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
    if (vtxo.renewalDueAt(tip, widget.renewalThresholdBlocks)) {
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

  bool _matches(ArkVtxo vtxo, _VtxoFilter filter) => switch (filter) {
    _VtxoFilter.all => true,
    _VtxoFilter.active => _kind(vtxo) == _VtxoKind.active,
    _VtxoFilter.expiring => _kind(vtxo) == _VtxoKind.expiring,
    _VtxoFilter.expired => _kind(vtxo) == _VtxoKind.expired,
    _VtxoFilter.locked => _kind(vtxo) == _VtxoKind.locked,
  };

  String _state(ArkLocalizations l10n, ArkVtxo vtxo) => switch (vtxo.state) {
    ArkVtxoState.spendable => l10n.spendableState,
    ArkVtxoState.locked => l10n.lockedState,
    ArkVtxoState.spent => l10n.spentState,
    ArkVtxoState.exited => l10n.exitedState,
    ArkVtxoState.unknown => l10n.unknownState,
    ArkVtxoState.abandonedBoard => l10n.abandonedBoardState,
  };

  String _about(ArkLocalizations l10n, int blocks) => blocks < _blocksPerDay
      ? l10n.vtxosAboutHours(
          (blocks / _blocksPerHour).round().clamp(1, _blocksPerDay),
        )
      : l10n.vtxosAboutDays((blocks / _blocksPerDay).round());

  /// When the movement that produced [vtxo] happened. Funds recovered from
  /// the server have no local history, so their creation time is unknown.
  DateTime? _createdAt(ArkSnapshot snapshot, ArkVtxo vtxo) => snapshot.movements
      .where((m) => m.outputVtxoIds.contains(vtxo.id))
      .map((m) => m.createdAt)
      .nonNulls
      .firstOrNull;

  /// One-line status under a row's amount.
  String _rowStatus(ArkLocalizations l10n, ArkVtxo vtxo) {
    final blocks = _blocksLeft(vtxo);
    return switch (_kind(vtxo)) {
      _VtxoKind.locked => l10n.vtxosLocked,
      _VtxoKind.expired => l10n.vtxosExpired,
      _VtxoKind.expiring when blocks != null => l10n.vtxosExpiringIn(
        _about(l10n, blocks),
      ),
      _VtxoKind.active when blocks != null => l10n.vtxosExpiresIn(
        _about(l10n, blocks),
      ),
      _ => _state(l10n, vtxo),
    };
  }

  String _short(String value) => value.length <= 20
      ? value
      : '${value.substring(0, 8)}…${value.substring(value.length - 6)}';

  String _filterLabel(ArkLocalizations l10n, _VtxoFilter filter) =>
      switch (filter) {
        _VtxoFilter.all => l10n.vtxoAll,
        _VtxoFilter.active => l10n.vtxosFilterActive,
        _VtxoFilter.expiring => l10n.vtxosFilterExpiring,
        _VtxoFilter.expired => l10n.vtxoExpired,
        _VtxoFilter.locked => l10n.vtxosFilterLocked,
      };

  String _noneLabel(ArkLocalizations l10n) => switch (_filter) {
    _VtxoFilter.all => l10n.vtxosNoneAll,
    _VtxoFilter.active => l10n.vtxosNoneActive,
    _VtxoFilter.expiring => l10n.vtxosNoneExpiring,
    _VtxoFilter.expired => l10n.vtxosNoneExpired,
    _VtxoFilter.locked => l10n.vtxosNoneLocked,
  };

  /// What limits the data shown, as a quiet grey line: never a bare
  /// "Unavailable", and nothing while a renewal is simply under way.
  String? _warnings(ArkLocalizations l10n, ArkSnapshot snapshot) {
    return snapshot.stale
        ? l10n.stale
        : snapshot.recovery != ArkRecoveryStatus.complete
        ? l10n.recovery
        : !_observed(snapshot)
        ? l10n.vtxosIncomplete
        : null;
  }

  Widget _details(ArkLocalizations l10n, ArkVtxo vtxo) {
    final snapshot = widget.snapshot;
    final kind = _kind(vtxo);
    final blocks = _blocksLeft(vtxo);
    final eligible = _eligible(snapshot).contains(vtxo.id);
    final canRenew =
        (kind == _VtxoKind.active || kind == _VtxoKind.expiring) &&
        !_renewing(vtxo);
    final account = snapshot.account;
    final renewing = _renewing(vtxo);
    final headline = switch (kind) {
      _VtxoKind.locked => l10n.vtxosLocked,
      _VtxoKind.expiring => l10n.vtxosExpiring,
      _ => _rowStatus(l10n, vtxo),
    };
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
            network: snapshot.account.network,
            failureMessage: l10n.unavailable,
          );
    final note = switch (kind) {
      // "Renewing" above says it all; the round needs nothing from the user.
      _ when renewing => null,
      // Action needed: the app's warning card.
      _VtxoKind.expiring => l10n.vtxosRenewNoteDue(
        widget.renewalThresholdBlocks.toString(),
      ),
      _VtxoKind.active => l10n.vtxosRenewNote(
        (widget.renewalThresholdBlocks / _blocksPerDay).ceil().clamp(1, 365),
      ),
      _VtxoKind.expired => l10n.vtxosExpiredNote,
      _VtxoKind.locked => l10n.vtxosLockedNote,
      _VtxoKind.other => null,
    };
    return ArkVtxoDetailsPage(
      data: ArkVtxoDetailsData(
        amount: formatArkObservedSats(context, vtxo.amount),
        headline: headline,
        warning: _warnings(l10n, snapshot),
        note: note,
        noteWarning: kind == _VtxoKind.expiring || kind == _VtxoKind.expired,
        canRenew: canRenew,
        tone: switch (kind) {
          _VtxoKind.active => ArkVtxoDetailTone.active,
          _VtxoKind.expiring => ArkVtxoDetailTone.expiring,
          _VtxoKind.expired => ArkVtxoDetailTone.expired,
          _VtxoKind.locked => ArkVtxoDetailTone.locked,
          _VtxoKind.other => ArkVtxoDetailTone.other,
        },
        rows: [
          ArkVtxoDetailRowData(
            label: l10n.state,
            // A VTXO being renewed cannot be spent until its round.
            displayValue: kind == _VtxoKind.expired
                ? l10n.vtxosExpired
                : renewing
                ? l10n.lockedState
                : _state(l10n, vtxo),
          ),
          ArkVtxoDetailRowData(
            label: l10n.vtxosExpires,
            displayValue: l10n.vtxosBlockHeight(vtxo.expiryHeight.toString()),
          ),
          ArkVtxoDetailRowData(
            label: l10n.vtxosBlocksLeft,
            displayValue: switch (blocks) {
              null => l10n.unknown,
              <= 0 => '0',
              final left => l10n.vtxosBlocksLeftValue(
                left.toString(),
                _about(l10n, left),
              ),
            },
          ),
          if (_createdAt(snapshot, vtxo) case final created?)
            ArkVtxoDetailRowData(
              label: l10n.vtxoCreated,
              displayValue: DateFormat.yMMMMd(
                Localizations.localeOf(context).toString(),
              ).add_jm().format(created.toLocal()),
            ),
          ArkVtxoDetailRowData(
            label: l10n.vtxosId,
            displayValue: _short(vtxo.id),
            copyValue: vtxo.id,
            copiedMessage: l10n.vtxosIdCopied,
            copyLabel: l10n.copy,
            shareLabel: l10n.detailsShare,
            onShare: AddressIdentifierSheet.shareAction(
              context,
              address: vtxo.id,
              failureMessage: l10n.unavailable,
            ),
          ),
          ArkVtxoDetailRowData(
            label: l10n.vtxosAnchorPoint,
            displayValue: switch (vtxo.anchor) {
              final anchor? => _short(anchor),
              null => l10n.unknown,
            },
            copyValue: vtxo.anchor,
            copiedMessage: l10n.vtxosAnchorCopied,
            copyLabel: l10n.copy,
            shareLabel: l10n.detailsShare,
            onShare: switch (vtxo.anchor) {
              final value? => AddressIdentifierSheet.shareAction(
                context,
                address: value,
                failureMessage: l10n.unavailable,
              ),
              null => null,
            },
            explorerLabel: onAnchorExplorer == null
                ? null
                : l10n.detailsViewInExplorer,
            onExplorer: onAnchorExplorer,
          ),
        ],
      ),
      copy: ArkVtxoDetailsCopy(
        vtxoDetails: l10n.vtxoDetails,
        vtxosRenew: l10n.vtxosRenew,
      ),
      onBack: _closeDetails,
      onRenew: eligible ? () => unawaited(_renew(account, vtxo.id)) : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = arkLocalizationsOf(context);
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
      final amount = formatArkObservedSats(context, vtxo.amount);
      final status = _rowStatus(l10n, vtxo);
      return ArkVtxoRowData(
        id: vtxo.id,
        amount: amount,
        status: status,
        semantics: l10n.vtxosRowSemantics(amount, status),
        tone: switch (_kind(vtxo)) {
          _VtxoKind.expiring => ArkVtxoTone.expiring,
          _VtxoKind.expired => ArkVtxoTone.expired,
          _VtxoKind.locked => ArkVtxoTone.locked,
          _ => ArkVtxoTone.normal,
        },
      );
    }

    final filters = [
      for (final filter in _VtxoFilter.values)
        ArkVtxoFilterData(
          index: filter.index,
          label: l10n.vtxosFilterCount(
            _filterLabel(l10n, filter),
            shown.where((v) => _matches(v, filter)).length,
          ),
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
          warning: _warnings(l10n, snapshot),
          emptyLabel: shown.isEmpty && _observed(snapshot)
              ? (_filter == _VtxoFilter.all
                    ? l10n.vtxosEmptyAll
                    : _noneLabel(l10n))
              : null,
          noneLabel: _noneLabel(l10n),
          filters: filters,
          summary: shown.isEmpty
              ? null
              : ArkVtxoSummaryData(
                  total: formatArkObservedSats(
                    context,
                    knowable ? Sats(total) : null,
                  ),
                  detail: !knowable
                      ? null
                      : next == null
                      ? l10n.vtxosCount(live.length)
                      : l10n.vtxosCountNextExpiry(
                          live.length,
                          _about(l10n, next),
                        ),
                ),
          rows: values.map(row).toList(),
        ),
        copy: ArkVtxosCopy(
          vtxosTotalInArk: l10n.vtxosTotalInArk,
          vtxosEmptyBody: l10n.vtxosEmptyBody,
          vtxosBoardToArk: l10n.vtxosBoardToArk,
          vtxos: l10n.vtxos,
          filterTooltip: l10n.vtxosFilter,
        ),
        details: details == null ? null : _details(l10n, details),
        onBack: () => Navigator.maybePop(context),
        onBoard: widget.onBoard,
        onOpenFilters: () => ArkVtxosFilterSheet.show(
          context,
          title: l10n.vtxosFilter,
          filters: filters,
          onSelected: (index) =>
              setState(() => _filter = _VtxoFilter.values[index]),
        ),
        onOpen: (id) => _openDetails(snapshot.account, id),
      ),
    );
  }
}

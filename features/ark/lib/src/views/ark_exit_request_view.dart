import 'dart:async';

import 'package:ark/ark.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:ark_pages/ark_pages.dart'
    show
        ArkExitChoiceData,
        ArkExitEstimateData,
        ArkExitRequestCopy,
        ArkExitRequestData,
        ArkExitRequestPage;
import 'package:primitives/primitives.dart';

import '../domain/ark_failure.dart';
import '../domain/ark_exit_candidates.dart';
import '../presentation/ark_failure_l10n.dart';
import '../presentation/ark_l10n.dart';
import '../presentation/ark_operation_cubit.dart';
import '../ark_amount.dart';
import '../ark_exit_start_sheet.dart';

/// Collects one foreground intent; the native quote revalidates all authority.
class ArkExitRequestView extends StatefulWidget {
  final ArkSnapshot snapshot;
  final List<String>? claimIds;

  /// Reviews a claim on its own screen.
  final ValueChanged<ArkQuoteRequest> onReview;

  /// Quotes an emergency exit: an estimate here, then one per destination in
  /// the start sheet. Without it an exit cannot be priced or started.
  final ArkOperationCubit Function(ArkQuoteRequest request)? quote;

  /// The Secure Bitcoin wallet's next address, offered as the destination.
  final Future<Result<String, ArkFailure>> Function()? secureBitcoinAddress;

  /// An exit was started, or may have been.
  final ValueChanged<ArkExitOutcome>? onStarted;

  /// Funds the reserve for a fresh exit quote before it starts.
  final Future<Result<ArkExitReserveFunding, ArkFailure>> Function(
    ArkQuote quote,
  )?
  fundFees;

  final Future<Result<String?, ArkFailure>> Function(List<String>)?
  savedDestination;

  const ArkExitRequestView({
    super.key,
    required this.snapshot,
    required this.onReview,
    this.claimIds,
    this.quote,
    this.secureBitcoinAddress,
    this.onStarted,
    this.fundFees,
    this.savedDestination,
  });

  @override
  State<ArkExitRequestView> createState() => _ArkExitRequestViewState();
}

class _ArkExitRequestViewState extends State<ArkExitRequestView> {
  String _destination = '', _maximum = '';
  bool _consumed = false;
  bool _selectedOnly = false;
  final Set<String> _selected = {};
  int _revision = 0;
  ArkOperationCubit? _estimate;
  StreamSubscription<ArkOperationState>? _estimateChanges;
  String? _estimatedFor;

  @override
  void initState() {
    super.initState();
    _reestimate();
  }

  @override
  void dispose() {
    _dropEstimate();
    super.dispose();
  }

  void _dropEstimate() {
    unawaited(_estimateChanges?.cancel());
    unawaited(_estimate?.close());
    _estimateChanges = null;
    _estimate = null;
  }

  /// Prices the exit of the VTXOs now chosen, once per distinct choice.
  void _reestimate() {
    final quote = widget.quote;
    final snapshot = widget.snapshot;
    final ids = _ids;
    final key = '${snapshot.account.canonical}|${ids.join(',')}';
    if (widget.claimIds != null || quote == null) return;
    if (_estimate != null && key == _estimatedFor) return;
    _dropEstimate();
    _estimatedFor = key;
    if (ids.isEmpty) return;
    final cubit = quote(ArkQuoteRequest.emergencyExit(ids: ids));
    _estimate = cubit;
    _estimateChanges = cubit.stream.listen((_) {
      if (mounted) setState(() {});
    });
    unawaited(cubit.load());
  }

  /// The estimate for exactly the VTXOs now chosen on this account.
  ArkQuote? get _estimated {
    final ids = _ids;
    return switch (_estimate?.state) {
      ArkOperationReview(:final quote)
          when quote.kind == ArkOperationKind.emergencyExit &&
              quote.account == widget.snapshot.account &&
              quote.selectedIds.toSet().containsAll(ids) &&
              ids.toSet().containsAll(quote.selectedIds) =>
        quote,
      _ => null,
    };
  }

  BigInt? _positive(String raw, BigInt maximum) {
    if (!RegExp(r'^[0-9]+$').hasMatch(raw)) return null;
    final value = BigInt.tryParse(raw);
    return value != null && value > BigInt.zero && value <= maximum
        ? value
        : null;
  }

  Iterable<ArkVtxo> get _eligible => widget.snapshot.vtxos.where(
    (vtxo) => vtxo.state == ArkVtxoState.spendable && !vtxo.pendingRound,
  );

  List<String> get _ids =>
      widget.claimIds ??
      [
        for (final vtxo in arkExitCandidates(widget.snapshot))
          if (!_selectedOnly || _selected.contains(vtxo.id)) vtxo.id,
      ];

  bool _current(ArkExitRequestView rendered, int revision) =>
      mounted &&
      !_consumed &&
      identical(rendered, widget) &&
      revision == _revision;

  /// A claim request; exits are quoted by [_reestimate] and the start sheet.
  ArkQuoteRequest? _request() {
    final snapshot = widget.snapshot;
    final ids = _ids;
    final maximum = _positive(_maximum, BigInt.from(2100000000000000));
    if (widget.claimIds == null ||
        snapshot.stale ||
        snapshot.tipHeight == null ||
        ids.isEmpty ||
        ids.toSet().length != ids.length ||
        maximum == null ||
        _destination.trim().isEmpty) {
      return null;
    }
    if (!ids.every(
      (id) =>
          snapshot.exitDetails
              .where(
                (exit) =>
                    exit.id == id && exit.status == ArkExitStatus.claimable,
              )
              .length ==
          1,
    )) {
      return null;
    }
    return ArkQuoteRequest.claim(
      ids: ids,
      destination: _destination.trim(),
      maxFee: Sats(maximum),
    );
  }

  void _edit(ArkExitRequestView rendered, int revision, VoidCallback change) {
    if (_current(rendered, revision)) {
      setState(() {
        change();
        ++_revision;
      });
      _reestimate();
    }
  }

  void _review(ArkExitRequestView rendered, int revision) {
    if (!_current(rendered, revision)) return;
    final request = _request();
    if (request == null) return;
    setState(() => _consumed = true);
    rendered.onReview(request);
  }

  /// The start sheet picks the destination, quotes it and holds to start.
  Future<void> _openStart(ArkExitRequestView rendered, int revision) async {
    final estimate = _estimated;
    final quote = rendered.quote;
    if (!_current(rendered, revision) || estimate == null || quote == null) {
      return;
    }
    final outcome = await ArkExitStartSheet.show(
      context,
      account: rendered.snapshot.account,
      ids: _ids,
      allEligible: !_selectedOnly,
      estimate: estimate,
      quote: quote,
      secureBitcoinAddress: rendered.secureBitcoinAddress,
      fundFees: rendered.fundFees,
      savedDestination: switch (rendered.savedDestination) {
        final read? => () => read(_ids),
        null => null,
      },
    );
    if (outcome == null || !_current(rendered, revision)) return;
    setState(() => _consumed = true);
    rendered.onStarted?.call(outcome);
  }

  /// Unknown stays unknown: stale or incomplete inventories have no total.
  Sats? _value() {
    final ids = _ids;
    if (widget.snapshot.stale ||
        (widget.claimIds == null && !widget.snapshot.vtxoInventoryComplete)) {
      return null;
    }
    final values = widget.claimIds == null
        ? widget.snapshot.vtxos
              .where((vtxo) => ids.contains(vtxo.id))
              .map((vtxo) => vtxo.amount.value)
        : widget.snapshot.exitDetails
              .where((exit) => ids.contains(exit.id))
              .map((exit) => exit.amount.value);
    return Sats(values.fold(BigInt.zero, (sum, value) => sum + value));
  }

  @override
  void didUpdateWidget(ArkExitRequestView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.snapshot.account != widget.snapshot.account) {
      _destination = _maximum = '';
      _selectedOnly = false;
      _selected.clear();
      ++_revision;
    }
    if (!identical(oldWidget.snapshot, widget.snapshot)) {
      _estimatedFor = null;
      _reestimate();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = arkLocalizationsOf(context);
    final rendered = widget;
    final revision = _revision;
    final ids = _ids;
    final claim = widget.claimIds != null;
    final ready =
        !_consumed && (claim ? _request() != null : _estimated != null);
    final eligible = _eligible.toList();
    final tip = rendered.snapshot.stale ? null : rendered.snapshot.tipHeight;
    final quote = _estimated;
    final claimFee = quote?.claimFee;
    final estimateState = _estimate?.state;
    return ArkExitRequestPage(
      data: ArkExitRequestData(
        claim: claim,
        ready: ready,
        selectedOnly: _selectedOnly,
        consumed: _consumed,
        ids: ids,
        value: formatArkObservedSats(context, _value()),
        destination: _destination,
        maximum: _maximum,
        eligible: [
          if (_selectedOnly && !claim)
            for (final vtxo in eligible)
              ArkExitChoiceData(
                id: vtxo.id,
                selected: _selected.contains(vtxo.id),
                amount: formatArkObservedSats(context, vtxo.amount),
                expiry: tip == null
                    ? null
                    : vtxo.expiryHeight > tip
                    ? l10n.exitVtxoExpiresIn(vtxo.expiryHeight - tip)
                    : l10n.exitVtxoExpired,
              ),
        ],
        fees: ArkExitEstimateData(
          loading: estimateState is ArkOperationLoading,
          total: quote == null || claimFee == null
              ? null
              : formatArkSats(context, Sats(quote.fee.value + claimFee.value)),
          failure: switch (estimateState) {
            ArkOperationFailed(:final failure) => failure.toTranslated(context),
            _ => null,
          },
          breakdown: quote == null
              ? null
              : (
                  broadcast: formatArkSats(context, quote.fee),
                  claim: formatArkObservedSats(context, claimFee),
                  net: formatArkSats(context, quote.net),
                ),
        ),
      ),
      copy: ArkExitRequestCopy(
        exitChooseAtLeastOne: l10n.exitChooseAtLeastOne,
        exitAllEligible: l10n.exitAllEligible,
        exitSelected: l10n.exitSelected,
        exitSendFundsTo: l10n.exitSendFundsTo,
        exitBitcoinAddress: l10n.exitBitcoinAddress,
        claimDestination: l10n.claimDestination,
        exitFeesTitle: l10n.exitFeesTitle,
        exitFeesAfterReview: l10n.exitFeesAfterReview,
        exitMaximumClaimFee: l10n.exitMaximumClaimFee,
        exitChooseVtxos: l10n.exitChooseVtxos,
        exitClearAll: l10n.exitClearAll,
        exitSelectAll: l10n.exitSelectAll,
        exitEstimatedTotalFees: l10n.exitEstimatedTotalFees,
        exitBroadcastFees: l10n.exitBroadcastFees,
        exitBroadcastFeesNote: l10n.exitBroadcastFeesNote,
        exitClaimFee: l10n.exitClaimFee,
        exitClaimFeeNote: l10n.exitClaimFeeNote,
        exitEstimatedToReceive: l10n.exitEstimatedToReceive,
        exitFeesEstimateNote: l10n.exitFeesEstimateNote,
        title: claim ? l10n.exitClaimTitle : l10n.newEmergencyExit,
        intro: claim ? l10n.exitClaimBody : l10n.exitChooseBody,
        confirm: claim ? l10n.exitReviewClaim : l10n.exitReviewExit,
        count: claim
            ? l10n.exitClaimCount
            : _selectedOnly
            ? l10n.exitSelected
            : l10n.exitAvailableVtxos,
        value: _selectedOnly ? l10n.exitSelectedValue : l10n.exitAvailableValue,
        loadingLabel: l10n.loading,
      ),
      onBack: () => Navigator.pop(context),
      onContinue: () => claim
          ? _review(rendered, revision)
          : unawaited(_openStart(rendered, revision)),
      onSelectMode: (selected) =>
          _edit(rendered, revision, () => _selectedOnly = selected),
      onSelectAll: (selected) => _edit(rendered, revision, () {
        if (selected) {
          _selected.addAll(eligible.map((v) => v.id));
        } else {
          _selected.clear();
        }
      }),
      onSelectVtxo: (id, selected) => _edit(rendered, revision, () {
        if (selected) {
          _selected.add(id);
        } else {
          _selected.remove(id);
        }
      }),
      onDestination: (value) =>
          _edit(rendered, revision, () => _destination = value),
      onMaximum: (value) => _edit(rendered, revision, () => _maximum = value),
    );
  }
}

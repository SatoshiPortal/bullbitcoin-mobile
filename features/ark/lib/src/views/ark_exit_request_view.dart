import 'dart:async';

import 'package:ark/ark.dart';
import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart';

import '../ark_amount.dart';
import '../ark_exit_start_sheet.dart';
import '../domain/ark_exit_candidates.dart';
import '../domain/ark_failure.dart';
import '../presentation/ark_failure_l10n.dart';
import '../presentation/ark_operation_cubit.dart';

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

  const ArkExitRequestView({
    super.key,
    required this.snapshot,
    required this.onReview,
    this.claimIds,
    this.quote,
    this.secureBitcoinAddress,
    this.onStarted,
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

  /// Leaves out the VTXOs that cost more to exit than they are worth.
  bool _economicalOnly = true;

  /// The fee rate of the latest estimate, which decides which VTXOs those are.
  FeeRate? _rate;

  /// The latest total fees estimated for a choice of VTXOs.
  final Map<String, BigInt> _totals = {};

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

  /// Prices the exit of the VTXOs now chosen, once per distinct choice and block. A quote publishes a snapshot of its own, so a new snapshot alone must not ask for another.
  void _reestimate() {
    final quote = widget.quote;
    final snapshot = widget.snapshot;
    final ids = _ids;
    final key =
        '${snapshot.account.canonical}|${snapshot.tipHeight}|${ids.join(',')}';
    if (widget.claimIds != null || quote == null) return;
    if (_estimate != null && key == _estimatedFor) return;
    _dropEstimate();
    _estimatedFor = key;
    if (ids.isEmpty) return;
    final cubit = quote(ArkQuoteRequest.emergencyExit(ids: ids));
    _estimate = cubit;
    _estimateChanges = cubit.stream.listen((state) {
      if (!mounted) return;
      setState(() => _learn(state));
      // The fee rate says which VTXOs are worth exiting: the choice may have changed with it.
      _reestimate();
    });
    unawaited(cubit.load());
  }

  void _learn(ArkOperationState state) {
    if (state case ArkOperationReview(:final quote)
        when quote.kind == ArkOperationKind.emergencyExit) {
      _rate = quote.feeRate ?? _rate;
      _totals[_choice(quote.selectedIds)] =
          quote.fee.value + (quote.claimFee?.value ?? BigInt.zero);
    }
  }

  String _choice(Iterable<String> ids) => (ids.toList()..sort()).join(',');

  /// The VTXOs an exit can take that cost more to exit than they are worth, at the fee rate of the latest estimate. None before a first estimate.
  Set<String> get _uneconomical {
    final rate = _rate;
    if (rate == null || widget.claimIds != null) return const {};
    return {
      for (final vtxo in arkExitCandidates(widget.snapshot))
        if (vtxo.uneconomicalToExit(rate)) vtxo.id,
    };
  }

  ArkExitEconomyData? _economy(List<ArkVtxo> eligible) {
    if (widget.claimIds != null || _selectedOnly) return null;
    final uneconomical = _uneconomical;
    final leftOut = eligible.where((vtxo) => uneconomical.contains(vtxo.id));
    final all = _totals[_choice(eligible.map((vtxo) => vtxo.id))];
    final economical =
        _totals[_choice(
          eligible
              .where((vtxo) => !uneconomical.contains(vtxo.id))
              .map((vtxo) => vtxo.id),
        )];
    return ArkExitEconomyData(
      only: _economicalOnly,
      total: eligible.length,
      leftOutCount: leftOut.length,
      leftOutSats: leftOut.fold(
        BigInt.zero,
        (sum, vtxo) => sum + vtxo.amount.value,
      ),
      extraFeeSats: all != null && economical != null && all > economical
          ? all - economical
          : null,
    );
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

  List<String> get _ids {
    final claim = widget.claimIds;
    if (claim != null) return claim;
    final leftOut = _economicalOnly && !_selectedOnly
        ? _uneconomical
        : const <String>{};
    return [
      for (final vtxo in arkExitCandidates(widget.snapshot))
        if (_selectedOnly
            ? _selected.contains(vtxo.id)
            : !leftOut.contains(vtxo.id))
          vtxo.id,
    ];
  }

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
      allEligible:
          !_selectedOnly &&
          _ids.length == arkExitCandidates(rendered.snapshot).length,
      estimate: estimate,
      quote: quote,
      secureBitcoinAddress: rendered.secureBitcoinAddress,
    );
    // The exit started whatever the wallet published meanwhile.
    if (outcome == null || !mounted || _consumed) return;
    setState(() => _consumed = true);
    widget.onStarted?.call(outcome);
  }

  /// What the chosen VTXOs are worth. A claim of a stale inventory has no total; an exit always does, an unreachable server is what it is for.
  Sats? _value() {
    final ids = _ids;
    if (widget.claimIds != null && widget.snapshot.stale) return null;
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
      _economicalOnly = true;
      _rate = null;
      _totals.clear();
      _selected.clear();
      ++_revision;
    }
    if (!identical(oldWidget.snapshot, widget.snapshot)) _reestimate();
  }

  @override
  Widget build(BuildContext context) {
    final rendered = widget;
    final revision = _revision;
    final ids = _ids;
    final claim = widget.claimIds != null;
    final ready =
        !_consumed && (claim ? _request() != null : _estimated != null);
    final eligible = arkExitCandidates(rendered.snapshot).toList();
    final tip = rendered.snapshot.stale ? null : rendered.snapshot.tipHeight;
    final quote = _estimated;
    final claimFee = quote?.claimFee;
    final value = _value();
    final estimateState = _estimate?.state;
    return ArkExitRequestPage(
      data: ArkExitRequestData(
        claim: claim,
        ready: ready,
        selectedOnly: _selectedOnly,
        consumed: _consumed,
        ids: ids,
        valueSats: value?.value,
        hidden: !arkAmountsVisible(context),
        destination: _destination,
        maximum: _maximum,
        eligible: [
          if (_selectedOnly && !claim)
            for (final vtxo in eligible)
              ArkExitChoiceData(
                id: vtxo.id,
                selected: _selected.contains(vtxo.id),
                sats: vtxo.amount.value,
                blocksLeft: tip == null ? null : vtxo.expiryHeight - tip,
              ),
        ],
        fees: ArkExitEstimateData(
          loading: estimateState is ArkOperationLoading,
          totalSats: quote == null || claimFee == null
              ? null
              : quote.fee.value + claimFee.value,
          failure: switch (estimateState) {
            ArkOperationFailed(:final failure) => failure.toTranslated(context),
            _ => null,
          },
          breakdown: quote == null
              ? null
              : (
                  broadcast: quote.fee.value,
                  claim: claimFee?.value,
                  net: quote.net.value,
                  after:
                      (value?.value ?? quote.amount.value) -
                      quote.fee.value -
                      (claimFee?.value ?? BigInt.zero),
                ),
        ),
        economy: _economy(eligible),
      ),
      onBack: () => Navigator.pop(context),
      onContinue: () => claim
          ? _review(rendered, revision)
          : unawaited(_openStart(rendered, revision)),
      onSelectMode: (selected) =>
          _edit(rendered, revision, () => _selectedOnly = selected),
      onEconomicalOnly: (only) =>
          _edit(rendered, revision, () => _economicalOnly = only),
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

import 'dart:async';

import 'package:address_view/payment_destination.dart'
    show FullScreenScannerView;
import 'package:apocalypse/apocalypse.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:fees/fees.dart';
import 'package:fees_feature/fee_ui.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:hashcover/hashcover.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:satoshifier/satoshifier.dart' as sat show Network;
import 'package:satoshifier/satoshifier.dart'
    show Bip21, Bip21Parser, BitcoinAddress, BitcoinAddressParser;
import 'package:secrets/secrets.dart';

import '../generated/l10n/post_apocalypse_localizations.dart';
import 'post_apocalypse.dart';
import 'post_apocalypse_electrum.dart';
import 'post_apocalypse_l10n.dart';
import 'post_apocalypse_stateful_signing.dart';

/// Send screen for the Post-Apocalypse wallet.
class SendView extends StatefulWidget {
  const SendView({
    super.key,
    required this.facade,
    required this.apocalypse,
    required this.secrets,
    required this.electrum,
    required this.activeEnvironment,
    required this.homePath,
    this.fees,
    this.statefulSigning,
    this.locked,
  });

  final PostApocalypse facade;
  final Apocalypse apocalypse;
  final Secrets secrets;
  final PostApocalypseElectrum electrum;
  final ActiveEnvironmentReader activeEnvironment;
  final String homePath;
  final Fees? fees;
  final PostApocalypseStatefulSigning Function()? statefulSigning;
  final ({String address, BigInt amountSat})? locked;

  @override
  State<SendView> createState() => _SendViewState();
}

final class _PreparedPayment {
  const _PreparedPayment({
    required this.wallet,
    required this.prepared,
    required this.address,
    required this.requestedAmountSat,
    required this.amountSat,
    required this.feeSat,
    required this.feeRate,
    required this.apocalypseActive,
    required this.stateful,
  });

  final HashcoverWallet wallet;
  final PreparedSend prepared;
  final String address;
  final BigInt? requestedAmountSat;
  final BigInt amountSat;
  final BigInt feeSat;
  final BigInt feeRate;
  final bool apocalypseActive;
  final bool stateful;
}

final class _SignedPayment {
  const _SignedPayment({
    required this.wallet,
    required this.network,
    required this.tx,
    required this.apocalypseActive,
  });

  final HashcoverWallet wallet;
  final BitcoinNetwork network;
  final SignedTransaction tx;
  final bool apocalypseActive;
}

class _SendViewState extends State<SendView> {
  final _amountController = TextEditingController();
  late final ValueNotifier<BitcoinUnit> _unit = ValueNotifier(BitcoinUnit.sats);
  bool _unitReady = false;
  bool _recipientReady = false;
  String _address = '';
  String _normalizedRecipient = '';
  BigInt? _amountSat;
  bool _amountValid = false;
  bool _amountFromRequest = false;
  bool _sendAll = false;
  BigInt? _maxAmountSat;
  int? _balanceSat;
  FeeOptions? _feeOptions;
  FeeSelection _selectedFee = FeeSelection.fastest;
  BigInt? _customFeeRate;
  bool _feeRateEdited = false;
  bool _busy = false;
  bool _canSignStateful = false;
  bool _canStatefulChecked = false;
  bool _useStateless = false;
  String? _errorMessage;
  _PreparedPayment? _prepared;
  _SignedPayment? _signed;
  String? _txid;
  bool _showingStatus = true;

  bool get _locked => widget.locked != null;

  @override
  void initState() {
    super.initState();
    widget.apocalypse.state.addListener(_onApocalypseChanged);
    if (widget.locked case (:final address, :final amountSat)) {
      _address = address;
      _amountSat = amountSat;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await _loadFeeEstimate();
        if (mounted) await _onReview();
      });
      return;
    }
    unawaited(_loadFeeEstimate());
    unawaited(_loadBalance());
  }

  @override
  void didUpdateWidget(covariant SendView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.apocalypse != widget.apocalypse) {
      oldWidget.apocalypse.state.removeListener(_onApocalypseChanged);
      widget.apocalypse.state.addListener(_onApocalypseChanged);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_unitReady) {
      _unitReady = true;
      final scoped = BullAmountScope.maybeOf(context)?.snapshot.unit;
      if (scoped != null) _unit.value = scoped;
    }
  }

  @override
  void dispose() {
    widget.apocalypse.state.removeListener(_onApocalypseChanged);
    _signed = null;
    _amountController.dispose();
    _unit.dispose();
    super.dispose();
  }

  void _onApocalypseChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadFeeEstimate() async {
    final fees = widget.fees;
    if (fees == null) return;
    final active = switch (await widget.activeEnvironment
        .readActiveEnvironment()) {
      Ok(:final value) => value,
      Err() => null,
    };
    if (!mounted || active == null) return;
    final estimate = await fees.estimate(active.bitcoinNetwork);
    if (!mounted || _feeRateEdited) return;
    if (estimate case Ok(:final value)) {
      setState(() => _feeOptions = value);
    }
  }

  Future<HashcoverWallet?> _syncWallet() async =>
      switch (await widget.facade.syncedWallet()) {
        Ok(:final value) => value,
        Err() => null,
      };

  Future<void> _loadBalance() async {
    final wallet = await _syncWallet();
    if (!mounted || wallet == null) return;
    try {
      final bal = await wallet.balance();
      if (mounted) {
        setState(
          () => _balanceSat = (bal.confirmedSat + bal.pendingSat).toInt(),
        );
      }
    } on Exception {
      // MAX preview computes spendable balance on demand.
    }
  }

  void _update(VoidCallback fn) => setState(() {
    fn();
    _errorMessage = null;
  });

  BigInt? _presetRate(NetworkFee? fee) => switch (fee) {
    RelativeFee(:final satPerVbyte)
        when satPerVbyte.isFinite && satPerVbyte > 0 =>
      BigInt.from(satPerVbyte.ceil().clamp(1, 1000000)),
    _ => null,
  };

  BigInt get _effectiveFeeRate => switch (_selectedFee) {
    FeeSelection.fastest => _presetRate(_feeOptions?.fastest) ?? BigInt.from(2),
    FeeSelection.economic =>
      _presetRate(_feeOptions?.economic) ?? BigInt.from(2),
    FeeSelection.slow => _presetRate(_feeOptions?.slow) ?? BigInt.from(1),
    FeeSelection.custom => _customFeeRate ?? BigInt.from(2),
  };

  BigInt? get _parsedAmount => _sendAll ? null : _amountSat;
  BigInt? get _parsedFeeRate => _effectiveFeeRate;

  String _normalizeRecipient(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.toLowerCase().startsWith('bitcoin:')) {
      final uri = Uri.tryParse(trimmed);
      if (uri != null && uri.scheme == 'bitcoin' && uri.host.isEmpty) {
        return uri.path.trim();
      }
    }
    return trimmed;
  }

  void _setRecipient(String raw, {String? normalized, int? requestSats}) {
    final nextNormalized = normalized ?? _normalizeRecipient(raw);
    final changed = nextNormalized != _normalizedRecipient;
    _address = raw;
    _normalizedRecipient = nextNormalized;
    if (changed) _recipientReady = false;
    if (requestSats != null && requestSats > 0) {
      _signed = null;
      _sendAll = false;
      _maxAmountSat = null;
      _amountSat = BigInt.from(requestSats);
      _amountValid = true;
      _amountFromRequest = true;
      final amountText = '$requestSats';
      _amountController.value = TextEditingValue(
        text: amountText,
        selection: TextSelection.collapsed(offset: amountText.length),
      );
      return;
    }
    if (changed) {
      _signed = null;
      final hadMax = _sendAll;
      _sendAll = false;
      _maxAmountSat = null;
      if (hadMax || _amountFromRequest) {
        _amountSat = null;
        _amountValid = false;
        _amountFromRequest = false;
        _amountController.clear();
      }
    }
  }

  Future<void> _applyPaymentInput(String raw) async {
    final text = raw.trim();
    if (text.isEmpty) return;
    final parsed = await Bip21Parser.tryParse(text);
    if (!mounted) return;
    _update(() {
      if (parsed case Bip21(:final address, :final sats)) {
        _setRecipient(address, normalized: address.trim(), requestSats: sats);
      } else {
        _setRecipient(text, normalized: text);
      }
    });
  }

  Future<void> _onRecipientContinue() async {
    if (_address.trim().isEmpty || _busy) return;
    final l10n = context.paLoc;
    setState(() {
      _busy = true;
      _errorMessage = null;
    });
    await _applyPaymentInput(_address);
    if (!mounted) return;
    final env = await widget.activeEnvironment.readActiveEnvironment();
    if (!mounted) return;
    final BitcoinNetwork network;
    switch (env) {
      case Err():
        return _fail(l10n.sendFailedError);
      case Ok(:final value):
        network = value.bitcoinNetwork;
    }
    final parsed = await BitcoinAddressParser.tryParse(_address.trim());
    if (!mounted) return;
    if (parsed is! BitcoinAddress ||
        !_matchesBitcoinNetwork(parsed.network, network)) {
      return _fail(l10n.invalidAddressError);
    }
    final canStateful = await _checkCanSignStateful(
      await _syncWallet(),
      network: network,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _recipientReady = true;
      _canStatefulChecked = true;
      _canSignStateful = canStateful;
      if (!canStateful) _useStateless = false;
      _errorMessage = null;
    });
  }

  Future<bool> _checkCanSignStateful(
    HashcoverWallet? wallet, {
    BitcoinNetwork? network,
  }) async {
    final signing = widget.statefulSigning?.call();
    if (signing == null || wallet == null) return false;
    final net = switch (network) {
      final n? => n,
      null => switch (await widget.activeEnvironment.readActiveEnvironment()) {
        Ok(:final value) => value.bitcoinNetwork,
        Err() => null,
      },
    };
    if (net == null || !mounted) return false;
    return signing.canSignStateful(network: net, wallet: wallet);
  }

  Future<void> _pasteAddress() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted || data == null) return;
    final text = data.text;
    if (text != null) await _applyPaymentInput(text);
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _errorMessage = message;
    });
  }

  Future<_PreparedPayment?> _preparePayment({
    required HashcoverWallet wallet,
    required String address,
    required BigInt? amountSat,
    required BigInt feeRate,
    required bool apocalypseActive,
    required PostApocalypseLocalizations l10n,
  }) async {
    try {
      final PreparedSend prepared;
      final bool stateful;
      final signing = apocalypseActive && !(_canSignStateful && _useStateless)
          ? widget.statefulSigning?.call()
          : null;
      if (signing == null) {
        prepared = await wallet.prepareSend(
          address: address,
          amountSat: amountSat,
          feeRateSatPerVb: feeRate,
          path: apocalypseActive ? SpendPath.stateless : SpendPath.ecc,
        );
        stateful = false;
      } else {
        final env = await widget.activeEnvironment.readActiveEnvironment();
        if (!mounted) return null;
        if (env case Err()) {
          _fail(l10n.sendFailedError);
          return null;
        }
        final net =
            (env as Ok<Environment, PreferencesFailure>).value.bitcoinNetwork;
        switch (await signing.prepare(
          network: net,
          wallet: wallet,
          address: address,
          amountSat: amountSat,
          feeRateSatPerVb: feeRate,
        )) {
          case Ok(:final value):
            prepared = value.prepared;
            stateful = value.stateful;
          case Err(:final failure):
            _fail(
              failure.cause is HashcoverError_InsufficientFunds
                  ? l10n.insufficientFundsError
                  : l10n.sendFailedError,
            );
            return null;
        }
      }
      return _PreparedPayment(
        wallet: wallet,
        prepared: prepared,
        address: address,
        requestedAmountSat: amountSat,
        amountSat: prepared.amountSat,
        feeSat: prepared.feeSat,
        feeRate: feeRate,
        apocalypseActive: apocalypseActive,
        stateful: stateful,
      );
    } on HashcoverError_InsufficientFunds {
      _fail(l10n.insufficientFundsError);
    } on Exception {
      _fail(l10n.sendFailedError);
    }
    return null;
  }

  Future<void> _onReview() async {
    final address = _address.trim();
    final feeRate = _parsedFeeRate;
    if (address.isEmpty || feeRate == null || feeRate <= BigInt.zero) return;
    final amountSat = _sendAll ? null : _parsedAmount;
    if (!_sendAll && (amountSat == null || amountSat <= BigInt.zero)) return;

    final l10n = context.paLoc;
    setState(() {
      _busy = true;
      _errorMessage = null;
    });

    await widget.apocalypse.refresh();
    if (!mounted) return;
    final active = widget.apocalypse.state.value.active;

    final wallet = switch (await widget.facade.syncedWallet()) {
      Ok(:final value) => value,
      Err() => null,
    };
    if (!mounted) return;
    if (wallet == null) return _fail(l10n.sendFailedError);

    if (_locked && !_canStatefulChecked) {
      _canStatefulChecked = true;
      _canSignStateful = await _checkCanSignStateful(wallet);
      if (!mounted) return;
      if (!_canSignStateful) _useStateless = false;
    }

    final prepared = await _preparePayment(
      wallet: wallet,
      address: address,
      amountSat: amountSat,
      feeRate: feeRate,
      apocalypseActive: active,
      l10n: l10n,
    );
    if (!mounted || prepared == null) return;
    setState(() {
      _busy = false;
      _prepared = prepared;
      _signed = null;
    });
  }

  Future<void> _broadcastSigned(
    _SignedPayment kept,
    PostApocalypseLocalizations l10n,
  ) async {
    final res = await widget.electrum.run<String>(
      network: kept.network,
      operation: (connection) => kept.wallet.broadcast(
        rawTxHex: kept.tx.rawTxHex,
        connection: connection,
      ),
    );
    if (!mounted) return;
    switch (res) {
      case Ok(:final value):
        if (_locked) {
          _close(context, value);
          return;
        }
        setState(() {
          _busy = false;
          _signed = null;
          _txid = value;
        });
      case Err():
        _fail(l10n.sendFailedError);
    }
  }

  Future<void> _onSend() async {
    final draft = _prepared;
    if (draft == null) return;
    final l10n = context.paLoc;
    setState(() {
      _busy = true;
      _errorMessage = null;
    });

    Future<void> reprepare(String message, {required bool clearOnFail}) async {
      final refreshed = await _preparePayment(
        wallet: draft.wallet,
        address: draft.address,
        amountSat: draft.requestedAmountSat,
        feeRate: draft.feeRate,
        apocalypseActive: widget.apocalypse.state.value.active,
        l10n: l10n,
      );
      if (!mounted) return;
      if (refreshed == null) {
        if (clearOnFail) setState(() => _prepared = null);
        return;
      }
      setState(() {
        _busy = false;
        _prepared = refreshed;
        _errorMessage = message;
      });
    }

    await widget.apocalypse.refresh();
    if (!mounted) return;
    final active = widget.apocalypse.state.value.active;
    if (_signed case final kept?) {
      if (active == kept.apocalypseActive) {
        return _broadcastSigned(kept, l10n);
      }
      _signed = null;
      return reprepare(l10n.feeChangedNotice, clearOnFail: false);
    }
    if (active != draft.apocalypseActive) {
      return reprepare(l10n.feeChangedNotice, clearOnFail: false);
    }

    final fp = await widget.facade.activatedFingerprint();
    if (!mounted) return;
    if (fp == null) return _fail(l10n.sendFailedError);

    final secret = switch (await widget.secrets.fetch(fp)) {
      Ok(:final value) => value,
      Err() => null,
    };
    if (!mounted) return;
    if (secret == null) return _fail(l10n.sendFailedError);

    final env = await widget.activeEnvironment.readActiveEnvironment();
    if (!mounted) return;
    if (env case Err()) {
      return _fail(l10n.sendFailedError);
    }
    final net =
        (env as Ok<Environment, PreferencesFailure>).value.bitcoinNetwork;

    CounterReservation? reservation;
    if (draft.stateful) {
      final signing = widget.statefulSigning?.call();
      if (signing == null) {
        return reprepare(l10n.feeChangedNotice, clearOnFail: false);
      }
      reservation = await signing.reserve(
        network: net,
        wallet: draft.wallet,
        prepared: draft.prepared,
      );
      if (!mounted) return;
      if (reservation == null) {
        _canSignStateful = false;
        _useStateless = false;
        return reprepare(l10n.feeChangedNotice, clearOnFail: false);
      }
    }

    final signedRes = await secret.hashcover.sign(
      wallet: draft.wallet,
      prepared: draft.prepared,
      reservation: reservation,
    );
    if (!mounted) return;
    final SignedTransaction signed;
    switch (signedRes) {
      case Ok(:final value):
        signed = value;
      case Err(:final failure):
        await reprepare(
          _isInsufficientFundsFailure(failure)
              ? l10n.insufficientFundsError
              : l10n.sendFailedError,
          clearOnFail: true,
        );
        return;
    }
    final kept = _SignedPayment(
      wallet: draft.wallet,
      network: net,
      tx: signed,
      apocalypseActive: draft.apocalypseActive,
    );
    _signed = kept;
    await _broadcastSigned(kept, l10n);
  }

  void _backToForm() {
    setState(() {
      _prepared = null;
      _signed = null;
      _errorMessage = null;
    });
  }

  void _close(BuildContext context, [String? result]) {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      if (router.canPop()) {
        router.pop(result);
      } else if (!_locked) {
        router.go(widget.homePath);
      }
      return;
    }
    Navigator.of(context).maybePop(result);
  }

  List<String> _steps(PostApocalypseLocalizations l) => [
    l.recipientLabel,
    l.amountLabel,
    l.confirmStepLabel,
  ];
  String _stepSemantic(int i, String label) => '${i + 1}: $label';

  ({String name, String est}) _feeInfo(
    PostApocalypseLocalizations l,
    FeeSelection s,
  ) => switch (s) {
    FeeSelection.fastest => (name: l.feeFast, est: l.feeFastEstimate),
    FeeSelection.economic => (name: l.feeEconomy, est: l.feeEconomyEstimate),
    FeeSelection.slow => (name: l.feeSlow, est: l.feeSlowEstimate),
    FeeSelection.custom => (name: l.feeCustom, est: ''),
  };

  Widget _money(
    BuildContext ctx,
    int sats, {
    TextStyle? style,
    bool neg = false,
  }) => ValueListenableBuilder<BitcoinUnit>(
    valueListenable: _unit,
    builder: (c, u, _) {
      final txt = u == BitcoinUnit.sats
          ? FormatAmount.sats(sats)
          : '${Sats.fromInt(sats).toBitcoinText(u)} ${u.code}';
      return Semantics(
        button: true,
        child: GestureDetector(
          onTap: () => _unit.value = u == BitcoinUnit.btc
              ? BitcoinUnit.sats
              : BitcoinUnit.btc,
          child: Text(
            neg ? '− $txt' : txt,
            textAlign: TextAlign.end,
            style: (style ?? c.bullType.body).copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      );
    },
  );

  Future<void> _onMax(BuildContext context) async {
    final l10n = context.paLoc;
    final addr = _address.trim();
    if (addr.isEmpty) return;
    setState(() {
      _busy = true;
      _errorMessage = null;
    });
    final wallet = await _syncWallet();
    if (!mounted) return;
    if (wallet == null) return _fail(l10n.sendFailedError);

    final active = widget.apocalypse.state.value.active;
    final path = !active
        ? SpendPath.ecc
        : (_canSignStateful && !_useStateless
              ? SpendPath.stateful
              : SpendPath.stateless);

    Future<PreparedSend> prepareMax(SpendPath spendPath) => wallet.prepareSend(
      address: addr,
      amountSat: null,
      feeRateSatPerVb: _effectiveFeeRate,
      path: spendPath,
    );

    try {
      final PreparedSend p;
      if (path == SpendPath.stateful) {
        p = await prepareMax(SpendPath.stateful).catchError(
          (_) => prepareMax(SpendPath.stateless),
          test: (e) =>
              e is HashcoverError_NoStatefulState ||
              e is HashcoverError_NotEnoughCounters,
        );
      } else {
        p = await prepareMax(path);
      }
      if (!mounted) return;
      setState(() => _busy = false);
      final nav = Navigator.of(context);
      final ls = context.bullType.label.copyWith(fontWeight: FontWeight.w700);
      final sub = context.bullType.subtitle.copyWith(
        fontWeight: FontWeight.w700,
      );
      final feeInfo = _feeInfo(l10n, _selectedFee);
      final ok = await BullBottomSheet.show<bool>(
        context: context,
        child: SendWholeBalanceDialog(
          title: l10n.wholeBalanceTitle,
          description: l10n.wholeBalanceBody,
          balanceLabel: l10n.balanceLabel.replaceAll(':', ''),
          balance: _money(context, (p.amountSat + p.feeSat).toInt(), style: ls),
          feeLabel: '${l10n.networkFeeLabel} · ${feeInfo.name}',
          fee: _money(context, p.feeSat.toInt(), neg: true, style: ls),
          receivesLabel: l10n.recipientGetsLabel,
          receives: _money(context, p.amountSat.toInt(), style: sub),
          closeLabel: BullUiLocalizations.of(context).pickerClose,
          sendAllLabel: l10n.sendAllLabel,
          onClose: () => nav.pop(false),
          onSendAll: () => nav.pop(true),
        ),
      );
      if (!mounted || ok != true) return;
      _update(() {
        _signed = null;
        _sendAll = true;
        _maxAmountSat = p.amountSat;
        _amountSat = p.amountSat;
        _amountValid = p.amountSat > BigInt.zero;
        _amountFromRequest = false;
      });
    } on HashcoverError_InsufficientFunds {
      _fail(l10n.insufficientFundsError);
    } on Exception {
      _fail(l10n.sendFailedError);
    }
  }

  String _settingsLabel(PostApocalypseLocalizations l10n) =>
      '${l10n.advancedSettingsTitle} · ${_feeInfo(l10n, _selectedFee).name} · $_effectiveFeeRate ${l10n.customFeeUnitSatPerVb}';

  Future<void> _openSettings(BuildContext context) async {
    final l10n = context.paLoc;
    var custom = false;
    var changed = false;
    var raw = '${_customFeeRate ?? _effectiveFeeRate}';
    VoidCallback? refreshSheet;
    void onApoc() => refreshSheet?.call();
    widget.apocalypse.state.addListener(onApoc);
    await BullBottomSheet.show<void>(
      context: context,
      avoidKeyboard: true,
      child: StatefulBuilder(
        builder: (sc, setLocal) {
          refreshSheet = () {
            if (sc.mounted) setLocal(() {});
          };
          final close = BullUiLocalizations.of(sc).pickerClose;
          if (!custom) {
            final info = _feeInfo(l10n, _selectedFee);
            return SendPaymentSettings(
              title: l10n.advancedSettingsTitle,
              closeLabel: close,
              feeLabel: l10n.networkFeeLabel,
              feeChoices: {
                for (final f in FeeSelection.values) f: _feeInfo(l10n, f).name,
              },
              selectedFee: _selectedFee,
              feeDetail: Text(
                '$_effectiveFeeRate ${l10n.customFeeUnitSatPerVb}'
                '${info.est.isEmpty ? '' : ' · ${info.est}'}',
                style: sc.bullType.label,
              ),
              editLabel: l10n.editAction,
              showReplaceByFee: false,
              showMultipleRecipients: false,
              showCoins: false,
              extraSwitches:
                  widget.apocalypse.state.value.active && _canSignStateful
                  ? [
                      (
                        title: l10n.useStatelessTitle,
                        subtitle: l10n.useStatelessBody,
                        value: _useStateless,
                        onChanged: (v) {
                          setState(() {
                            _signed = null;
                            _useStateless = v;
                          });
                          changed = true;
                          setLocal(() {});
                        },
                      ),
                    ]
                  : const [],
              onClose: () => Navigator.pop(sc),
              onFeeSelected: (f) {
                if (f == FeeSelection.custom) {
                  setLocal(() => custom = true);
                  return;
                }
                setState(() {
                  _signed = null;
                  _selectedFee = f;
                  _feeRateEdited = true;
                });
                changed = true;
                setLocal(() {});
              },
              onCustomFeeEdit: _selectedFee == FeeSelection.custom
                  ? () => setLocal(() => custom = true)
                  : null,
            );
          }
          final maxFeeRate = BigInt.from(1000000);
          final trimmed = raw.trim();
          final parsed = BigInt.tryParse(trimmed);
          final err = trimmed.isEmpty
              ? null
              : parsed == null
              ? l10n.customFeeInvalidError
              : parsed < BigInt.one
              ? l10n.customFeeMinimumError
              : parsed > maxFeeRate
              ? l10n.customFeeTooHighError
              : null;
          return SendCustomFeeEditor(
            title: l10n.customFeeTitle,
            backLabel: l10n.customFeeBack,
            closeLabel: close,
            modes: {l10n.customFeeModeRate},
            selectedMode: l10n.customFeeModeRate,
            value: raw,
            unit: l10n.customFeeUnitSatPerVb,
            help: '',
            doneLabel: l10n.doneButton,
            error: err,
            onMode: (_) {},
            onChanged: (v) => setLocal(() => raw = v),
            onBack: () => setLocal(() => custom = false),
            onClose: () => Navigator.pop(sc),
            onSubmit:
                parsed != null && parsed >= BigInt.one && parsed <= maxFeeRate
                ? (_) {
                    setState(() {
                      _signed = null;
                      _selectedFee = FeeSelection.custom;
                      _customFeeRate = parsed;
                      _feeRateEdited = true;
                    });
                    changed = true;
                    setLocal(() => custom = false);
                  }
                : null,
          );
        },
      ),
    ).whenComplete(() {
      refreshSheet = null;
      widget.apocalypse.state.removeListener(onApoc);
    });
    if (mounted && _locked && changed) unawaited(_onReview());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.paLoc;
    if (_txid != null) return _buildSent(context, l10n);
    if (_prepared case final draft?) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && !_busy) {
            _locked ? _close(context) : _backToForm();
          }
        },
        child: _buildReview(context, l10n, draft),
      );
    }
    if (_locked) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && !_busy) _close(context);
        },
        child: Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                BullTopBar(
                  title: l10n.reviewPaymentTitle,
                  onBack: () {
                    if (!_busy) _close(context);
                  },
                ),
                Expanded(
                  child: Center(
                    child: _errorMessage == null
                        ? const CircularProgressIndicator()
                        : Padding(
                            padding: const EdgeInsets.all(20),
                            child: BullInfoCard(
                              description: _errorMessage ?? '',
                              tagColor: context.bull.error,
                              bgColor: context.bull.errorContainer,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final ready = _recipientReady;
    final trimmed = _address.trim();
    final balanceSat = _balanceSat;
    final amountSat = _amountSat;
    final overBalance =
        !_sendAll &&
        balanceSat != null &&
        amountSat != null &&
        amountSat > BigInt.from(balanceSat);
    final validAmt =
        _sendAll ||
        (!overBalance &&
            _amountValid &&
            (amountSat ?? BigInt.zero) > BigInt.zero);
    final body = context.bullType.body;
    return PopScope(
      canPop: !ready && !_busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && ready && !_busy) _update(() => _recipientReady = false);
      },
      child: SendPaymentView(
        notice: widget.apocalypse.state.value.active
            ? Localizations.override(
                context: context,
                delegates: const [apocalypseLocalizationsDelegate],
                child: const EccSpendsDisabledNote(),
              )
            : null,
        title: l10n.sendTitle,
        stepLabels: _steps(l10n),
        stepSemanticLabel: _stepSemantic,
        recipientLabel: l10n.recipientLabel,
        recipient: BullPaymentDestinationInput(
          value: _address,
          onChanged: (v) => _update(() => _setRecipient(v)),
          hint: l10n.pasteAddressHint,
          pasteLabel: MaterialLocalizations.of(context).pasteButtonLabel,
          scanLabel: l10n.scanAction,
          clearLabel: l10n.clearAction,
          onPaste: _pasteAddress,
          onScan: () => Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (_) => FullScreenScannerView(
                onScannedPaymentRequest: _applyPaymentInput,
              ),
            ),
          ),
          onClear: () => _update(() {
            _setRecipient('');
            _recipientReady = false;
          }),
          validAddress: ready ? Text(trimmed, style: body) : null,
          error: ready ? null : _errorMessage,
        ),
        amountLabel: l10n.amountLabel,
        amount: ValueListenableBuilder<BitcoinUnit>(
          valueListenable: _unit,
          builder: (_, u, _) => BullAmountInput(
            inCard: true,
            framed: true,
            canonicalUnit: BitcoinUnit.sats,
            bitcoinDisplayUnit: u,
            onBitcoinUnitChanged: (v) => _unit.value = v,
            amountController: _amountController,
            onEntryChanged: (e) => _update(() {
              if (e.isEdit) {
                _signed = null;
                _sendAll = false;
                _maxAmountSat = null;
                _amountFromRequest = false;
              }
              _amountSat = e.sats;
              _amountValid = e.isValid;
            }),
            isMax: _sendAll,
            maxAmountSat: _maxAmountSat,
            error: !ready
                ? null
                : overBalance
                ? l10n.insufficientFundsError
                : _errorMessage,
          ),
        ),
        balance: Wrap(
          spacing: BullSpacing.xxs,
          children: [
            Text(
              l10n.balanceLabel,
              style: body.copyWith(fontWeight: FontWeight.w500),
            ),
            if (_balanceSat case final b?)
              _money(context, b)
            else
              Text('—', style: body),
          ],
        ),
        fromLabel: l10n.fromLabel,
        wallet: BullBorderedTile(child: Text(l10n.walletTitle, style: body)),
        maxLabel: BullUiLocalizations.of(context).amountMax,
        settingsLabel: _settingsLabel(l10n),
        continueLabel: l10n.continueButton,
        recipientReady: ready,
        isBusy: _busy,
        showSettings: ready,
        onBack: () {
          if (_busy) return;
          ready ? _update(() => _recipientReady = false) : _close(context);
        },
        onSettings: () => _openSettings(context),
        onMax: ready && !_busy ? () => _onMax(context) : null,
        onContinue: _busy
            ? null
            : !ready
            ? (trimmed.isNotEmpty ? _onRecipientContinue : null)
            : (validAmt ? _onReview : null),
      ),
    );
  }

  Widget _buildReview(
    BuildContext context,
    PostApocalypseLocalizations l10n,
    _PreparedPayment draft,
  ) {
    final feeSat = draft.feeSat;
    final amtSat = draft.amountSat;
    final vbytes = (feeSat + draft.feeRate - BigInt.one) ~/ draft.feeRate;
    final body = context.bullType.body;
    return PaymentReviewPage(
      title: l10n.reviewPaymentTitle,
      stepLabels: _steps(l10n),
      stepSemanticLabel: _stepSemantic,
      youSendLabel: l10n.youSendLabel,
      amount: _money(context, amtSat.toInt(), style: context.bullType.headline),
      equivalent: '',
      recipients: [
        (
          label: l10n.toLabel,
          value: Text(draft.address, textAlign: TextAlign.end, style: body),
        ),
      ],
      fromLabel: l10n.fromLabel,
      source: Text(l10n.walletTitle, style: body),
      facts: [
        if (draft.apocalypseActive)
          (
            label: l10n.signatureLabel,
            value: Text(
              draft.stateful ? l10n.signatureStateful : l10n.signatureStateless,
              textAlign: TextAlign.end,
              style: body,
            ),
          ),
      ],
      feeLabel: l10n.networkFeeLabel,
      fee: _money(context, feeSat.toInt()),
      feeDetail:
          '${_feeInfo(l10n, _selectedFee).name} · ${draft.feeRate} ${l10n.customFeeUnitSatPerVb} · ${l10n.vbytesSize('$vbytes')}',
      totalLabel: l10n.totalLabel,
      total: _money(
        context,
        (amtSat + feeSat).toInt(),
        style: body.copyWith(fontWeight: FontWeight.w500),
      ),
      error: switch (_errorMessage) {
        final msg? => BullInfoCard(
          description: msg,
          tagColor: context.bull.error,
          bgColor: context.bull.errorContainer,
        ),
        null => null,
      },
      extra: _locked
          ? BullSettingsEntryTile(
              label: _settingsLabel(l10n),
              onPressed: _busy ? null : () => _openSettings(context),
            )
          : null,
      confirmLabel: _busy ? l10n.sendingButton : l10n.sendButton,
      confirming: _busy,
      onBack: () {
        if (!_busy) _locked ? _close(context) : _backToForm();
      },
      onConfirm: _busy ? null : _onSend,
    );
  }

  Widget _buildSent(BuildContext context, PostApocalypseLocalizations l10n) {
    final txid = _txid ?? '';
    final draft = _prepared;
    final amtSat = draft?.amountSat.toInt() ?? 0;
    final feeSat = draft?.feeSat.toInt() ?? 0;
    void close() => _close(context);
    TransactionDetailsRow row(String l, {String? v, Widget? w, String? copy}) =>
        TransactionDetailsRow(
          label: l,
          value: v,
          valueWidget: w,
          copyValue: copy,
          copiedMessage: copy == null ? null : l10n.copiedMessage,
        );
    return TransactionDetailsPage(
      showingStatus: _showingStatus,
      onClose: close,
      switcher: BullPaymentViewSwitch(
        showingStatus: _showingStatus,
        statusLabel: l10n.paymentStatusTab,
        detailsLabel: l10n.paymentDetailsTab,
        semanticsLabel: l10n.paymentViewsLabel,
        onStatus: () => setState(() => _showingStatus = true),
        onDetails: () => setState(() => _showingStatus = false),
      ),
      paymentStatus: TransactionPaymentStatusData(
        network: BullPaymentNetwork.bitcoin,
        direction: BullPaymentDirection.outgoing,
        phase: BullPaymentPhase.sending,
        progress: BullPaymentProgress(
          steps: [
            l10n.signingStatus,
            l10n.broadcastStatus,
            l10n.confirmedStatus,
          ],
          completed: 1,
          currentState: BullPaymentStepState.broadcast,
          sentStep: 1,
        ),
        status: l10n.paymentSentHeadline,
        title: l10n.sendTitle,
        explanation: l10n.pendingMempoolCopy,
        amountSat: amtSat,
      ),
      statusBottom: BullButton.primary(
        label: l10n.doneButton,
        onPressed: close,
      ),
      details: PendingTransactionPage(
        data: PendingTransactionData(title: l10n.transactionTitle),
        onClose: close,
        status: Text(
          l10n.paymentSentHeadline,
          style: context.bullType.body,
          textAlign: TextAlign.center,
        ),
        amount: _money(context, amtSat, style: context.bullType.headline),
        details: TransactionDetailsRows(
          rows: [
            row(l10n.transactionIdLabel, v: txid, copy: txid),
            if (draft != null) row(l10n.toLabel, v: draft.address),
            row(l10n.fromLabel, v: l10n.walletTitle),
            row(l10n.amountLabel, w: _money(context, amtSat)),
            row(l10n.networkFeeLabel, w: _money(context, feeSat)),
            row(l10n.totalLabel, w: _money(context, amtSat + feeSat)),
            row(l10n.statusLabel, v: l10n.pendingStatus),
          ],
        ),
      ),
    );
  }
}

bool _matchesBitcoinNetwork(
  sat.Network parsed,
  BitcoinNetwork active,
) => switch (active) {
  BitcoinNetwork.mainnet => parsed == sat.Network.bitcoinMainnet,
  BitcoinNetwork.testnet =>
    parsed == sat.Network.bitcoinTestnet || parsed == sat.Network.bitcoinSignet,
  BitcoinNetwork.signet =>
    parsed == sat.Network.bitcoinSignet || parsed == sat.Network.bitcoinTestnet,
  BitcoinNetwork.regtest => parsed == sat.Network.bitcoinRegtest,
};

bool _isInsufficientFundsFailure(SecretFailure failure) => switch (failure) {
  UseSecretFailure(:final logMessage) =>
    logMessage == 'HashcoverError_InsufficientFunds',
  _ => false,
};

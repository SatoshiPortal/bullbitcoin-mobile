import 'dart:async';

import 'package:apocalypse/apocalypse.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:fees/fees.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:hashcover/hashcover.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';

import '../generated/l10n/post_apocalypse_localizations.dart';
import 'post_apocalypse.dart';
import 'post_apocalypse_l10n.dart';
import 'post_apocalypse_stateful_signing.dart';

/// Send screen for the Post-Apocalypse wallet.
class SendView extends StatefulWidget {
  const SendView({
    super.key,
    required this.facade,
    required this.apocalypse,
    required this.secrets,
    required this.electrumUrl,
    required this.activeEnvironment,
    required this.homePath,
    this.fees,
    this.statefulSigning,
  });

  final PostApocalypse facade;
  final Apocalypse apocalypse;
  final Secrets secrets;
  final Future<String?> Function() electrumUrl;
  final ActiveEnvironmentReader activeEnvironment;
  final String homePath;
  final Fees? fees;
  final PostApocalypseStatefulSigning Function()? statefulSigning;

  @override
  State<SendView> createState() => _SendViewState();
}

final class _PreparedPayment {
  const _PreparedPayment({
    required this.wallet,
    required this.prepared,
    this.reservation,
    required this.address,
    required this.amountSat,
    required this.feeRate,
    required this.apocalypseActive,
  });

  final HashcoverWallet wallet;
  final PreparedSend prepared;
  final CounterReservation? reservation;
  final String address;
  final BigInt? amountSat;
  final BigInt feeRate;
  final bool apocalypseActive;
}

class _SendViewState extends State<SendView> {
  String _address = '';
  String _amount = '';
  bool _sendAll = false;
  String _feeRate = '2';
  bool _feeRateEdited = false;
  bool _busy = false;
  String? _errorMessage;
  _PreparedPayment? _prepared;
  String? _txid;

  @override
  void initState() {
    super.initState();
    unawaited(_loadFeeEstimate());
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
    if (estimate case Ok(
      value: FeeOptions(fastest: RelativeFee(:final satPerVbyte)),
    )) {
      if (satPerVbyte.isFinite && satPerVbyte > 0) {
        setState(() => _feeRate = '${satPerVbyte.ceil().clamp(1, 1000000)}');
      }
    }
  }

  void _update(VoidCallback fn) => setState(() {
    fn();
    _errorMessage = null;
  });

  BigInt? get _parsedAmount =>
      _sendAll ? null : BigInt.tryParse(_amount.trim());
  BigInt? get _parsedFeeRate => BigInt.tryParse(_feeRate.trim());

  bool get _inputsValid {
    if (_address.trim().isEmpty) return false;
    final fee = _parsedFeeRate;
    if (fee == null || fee <= BigInt.zero) return false;
    if (_sendAll) return true;
    final amt = _parsedAmount;
    return amt != null && amt > BigInt.zero;
  }

  Future<void> _pasteAddress() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted || data == null) return;
    final text = data.text?.trim() ?? '';
    if (text.isNotEmpty) _update(() => _address = text);
  }

  void _toggleSendAll(bool value) => _update(() {
    _sendAll = value;
    if (value) _amount = '';
  });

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
      CounterReservation? reservation;
      final signing = apocalypseActive ? widget.statefulSigning?.call() : null;
      if (signing == null) {
        prepared = await wallet.prepareSend(
          address: address,
          amountSat: amountSat,
          feeRateSatPerVb: feeRate,
          path: apocalypseActive ? SpendPath.stateless : SpendPath.ecc,
        );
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
            reservation = value.reservation;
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
        reservation: reservation,
        address: address,
        amountSat: amountSat,
        feeRate: feeRate,
        apocalypseActive: apocalypseActive,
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
    });
  }

  Future<void> _onSend() async {
    final draft = _prepared;
    if (draft == null) return;
    final l10n = context.paLoc;
    setState(() {
      _busy = true;
      _errorMessage = null;
    });

    await widget.apocalypse.refresh();
    if (!mounted) return;
    final active = widget.apocalypse.state.value.active;
    if (active != draft.apocalypseActive) {
      final refreshed = await _preparePayment(
        wallet: draft.wallet,
        address: draft.address,
        amountSat: draft.amountSat,
        feeRate: draft.feeRate,
        apocalypseActive: active,
        l10n: l10n,
      );
      if (!mounted || refreshed == null) return;
      setState(() {
        _busy = false;
        _prepared = refreshed;
        _errorMessage = l10n.feeChangedNotice;
      });
      return;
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

    final String? url;
    try {
      url = await widget.electrumUrl();
    } on Exception {
      return _fail(l10n.sendFailedError);
    }
    if (!mounted) return;
    if (url == null || url.trim().isEmpty) return _fail(l10n.sendFailedError);

    final res = await secret.hashcover.signAndBroadcast(
      wallet: draft.wallet,
      prepared: draft.prepared,
      reservation: draft.reservation,
      electrumUrl: url.trim(),
    );
    if (!mounted) return;
    switch (res) {
      case Ok(:final value):
        setState(() {
          _busy = false;
          _txid = value;
        });
      case Err(:final failure):
        _fail(
          _isInsufficientFundsFailure(failure)
              ? l10n.insufficientFundsError
              : l10n.sendFailedError,
        );
    }
  }

  void _backToForm() {
    setState(() {
      _prepared = null;
      _errorMessage = null;
    });
  }

  void _close(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      if (router.canPop()) {
        router.pop();
      } else {
        router.go(widget.homePath);
      }
      return;
    }
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.paLoc;
    final txid = _txid;
    if (txid != null) {
      return BullSuccessScreen(
        title: l10n.sendTitle,
        headline: l10n.paymentSentHeadline,
        message: BullCopyField(text: txid, copiedMessage: l10n.copiedMessage),
        onClose: () => _close(context),
        actions: [
          BullButton.primary(
            label: l10n.doneButton,
            onPressed: () => _close(context),
          ),
        ],
      );
    }

    final prepared = _prepared;
    if (prepared != null) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && !_busy) _backToForm();
        },
        child: _StepScaffold(
          title: l10n.reviewPaymentTitle,
          onBack: _busy ? null : _backToForm,
          errorMessage: _errorMessage,
          actionLabel: l10n.sendButton,
          loading: _busy,
          onAction: _busy ? null : _onSend,
          bodyChildren: [_ReviewTable(prepared: prepared)],
        ),
      );
    }

    final material = MaterialLocalizations.of(context);
    return _StepScaffold(
      title: l10n.sendTitle,
      onBack: () => _close(context),
      errorMessage: _errorMessage,
      actionLabel: l10n.reviewButton,
      loading: _busy,
      onAction: (_inputsValid && !_busy) ? _onReview : null,
      bodyChildren: [
        _FieldLabel(l10n.addressLabel),
        BullInputText(
          semanticLabel: l10n.addressLabel,
          value: _address,
          onChanged: (value) => _update(() => _address = value),
          maxLines: 1,
          rightIcon: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(material.pasteButtonLabel),
          ),
          onRightTap: _pasteAddress,
          rightActionLabel: material.pasteButtonLabel,
        ),
        const Gap(BullSpacing.md),
        _FieldLabel(l10n.amountSatsLabel),
        BullInputText(
          semanticLabel: l10n.amountSatsLabel,
          value: _amount,
          onChanged: (value) => _update(() => _amount = value),
          disabled: _sendAll,
          digitsOnly: true,
          maxLines: 1,
        ),
        const Gap(BullSpacing.sm),
        MergeSemantics(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: BullText(l10n.sendAllLabel, role: BullTextRole.body),
              ),
              BullSwitch(value: _sendAll, onChanged: _toggleSendAll),
            ],
          ),
        ),
        const Gap(BullSpacing.md),
        _FieldLabel(l10n.feeRateLabel),
        BullInputText(
          semanticLabel: l10n.feeRateLabel,
          value: _feeRate,
          onChanged: (value) => _update(() {
            _feeRate = value;
            _feeRateEdited = true;
          }),
          digitsOnly: true,
          maxLines: 1,
        ),
      ],
    );
  }
}

class _StepScaffold extends StatelessWidget {
  const _StepScaffold({
    required this.title,
    required this.onBack,
    required this.bodyChildren,
    required this.errorMessage,
    required this.actionLabel,
    required this.loading,
    required this.onAction,
  });

  final String title;
  final VoidCallback? onBack;
  final List<Widget> bodyChildren;
  final String? errorMessage;
  final String actionLabel;
  final bool loading;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return BullScaffold(
      body: SafeArea(
        child: Column(
          children: [
            BullTopBar(title: title, onBack: onBack),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(BullSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ...bodyChildren,
                    if (errorMessage case final error?) ...[
                      const Gap(BullSpacing.md),
                      BullText(
                        error,
                        role: BullTextRole.body,
                        color: context.bull.error,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(BullSpacing.md),
          child: BullButton.primary(
            label: actionLabel,
            loading: loading,
            onPressed: onAction,
          ),
        ),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: BullSpacing.xs),
      child: ExcludeSemantics(
        child: BullText(
          text,
          role: BullTextRole.label,
          fontWeight: FontWeight.w700,
          color: context.bull.text,
        ),
      ),
    );
  }
}

class _ReviewTable extends StatelessWidget {
  const _ReviewTable({required this.prepared});

  final _PreparedPayment prepared;

  @override
  Widget build(BuildContext context) {
    final l10n = context.paLoc;
    final colors = context.bull;
    final feeSat = prepared.prepared.feeSat;
    final amountSat = prepared.prepared.amountSat;
    final totalSat = amountSat + feeSat;
    final vbytes = (feeSat + prepared.feeRate - BigInt.one) ~/ prepared.feeRate;

    return BullDetailsTable(
      items: [
        BullDetailsTableItem(
          label: l10n.toLabel,
          displayValue: prepared.address,
        ),
        BullDetailsTableItem(
          label: l10n.amountLabel,
          displayValue: FormatAmount.sats(amountSat.toInt()),
        ),
        BullDetailsTableItem(
          label: l10n.networkFeeLabel,
          displayWidget: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                FormatAmount.sats(feeSat.toInt()),
                textAlign: TextAlign.end,
                style: context.bullType.body.copyWith(
                  fontWeight: FontWeight.w500,
                  color: colors.onSurface,
                ),
              ),
              Text(
                l10n.vbytesSize(vbytes.toString()),
                textAlign: TextAlign.end,
                style: context.bullType.caption.copyWith(
                  color: colors.textMuted,
                ),
              ),
            ],
          ),
        ),
        BullDetailsTableItem(
          label: l10n.totalLabel,
          displayValue: FormatAmount.sats(totalSat.toInt()),
        ),
      ],
    );
  }
}

bool _isInsufficientFundsFailure(SecretFailure failure) => switch (failure) {
  UseSecretFailure(:final logMessage) =>
    logMessage == 'HashcoverError_InsufficientFunds',
  _ => false,
};

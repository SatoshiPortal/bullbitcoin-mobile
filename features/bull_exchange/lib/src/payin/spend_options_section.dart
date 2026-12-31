import 'dart:async';

import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/payin/payin_coin_selection.dart';
import 'package:bull_exchange/src/payin/spend_options.dart';
import 'package:bull_exchange/src/payin/views/exchange_order_result.dart'
    show exchangeDetailsFiat;
import 'package:bull_ui/bull_ui.dart'
    show
        BullAmountText,
        BullAmountScope,
        BullBottomSheet,
        BullButton,
        BullDetailsTableItem,
        BullFeeLine,
        BullFeeSheet,
        BullFadingLinearProgress,
        BullNotice,
        BullNoticeTone,
        BullSwitchField,
        BullThemeX,
        BullTextLink,
        BullTypographyX,
        BullUiLocalizations,
        Gap,
        bullSignedAmount,
        BullAmountSign;
import 'package:fees/fees.dart';
import 'package:fees_feature/fee_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit, FormatAmount;

/// The copy of the spend options: sell and pay each ship their own strings.
typedef SpendOptionsLabels = ({
  String feePriority,
  String fastest,
  String networkFees,
  String advancedSettings,
  String replaceByFee,
  String selectCoins,
  String feesUnavailable,
});

/// The spend options of a sell or pay review, as before C5a: the fee
/// priority (shared fee sheet, presets and custom), the network fee of the
/// payin at that fee, the payjoin switch when the order offers payjoin, and
/// the advanced options (replace-by-fee, coins picked by hand). A failed
/// fee estimate says so and offers Retry; nothing is assumed.
class SpendOptionsSection extends StatelessWidget {
  const SpendOptionsSection({
    super.key,
    required this.spend,
    required this.changes,
    required this.current,
    required this.labels,
    required this.payjoinOffered,
    required this.amountSat,
    required this.exchangeRate,
    required this.fiatCurrency,
    required this.onEvent,
    this.reviewRate,
  });

  final SpendOptionsState spend;

  /// Later states of the options, for the sheets opened from here.
  final Stream<SpendOptionsState> changes;
  final SpendOptionsState Function() current;
  final SpendOptionsLabels labels;
  final bool payjoinOffered;
  final int amountSat;
  final double? exchangeRate;
  final String fiatCurrency;

  final void Function(SpendOptionsEvent event) onEvent;
  final (String, String)? reviewRate;

  /// False when the section draws no row: a review then leaves it out of
  /// its table, which would draw a divider for an empty one.
  bool get hasRows => switch (spend) {
    SpendFeesLoading() || SpendFeesUnavailable() => true,
    SpendOptionsReady(:final previews, :final selection) =>
      previews.slotFor(selection).feeSat != null || reviewRate != null,
    SpendOptionsNone() || SpendOptionsFixed() => reviewRate != null,
  };

  @override
  Widget build(BuildContext context) {
    final rate = reviewRate;
    final feeSat = switch (spend) {
      SpendOptionsReady(:final previews, :final selection) =>
        previews.slotFor(selection).feeSat,
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (rate != null && feeSat == null)
          BullDetailsTableItem(
            label: rate.$1,
            displayValue: rate.$2,
            mutedLabel: true,
          ),
        _options(context, rate, feeSat),
      ],
    );
  }

  Widget _options(BuildContext context, (String, String)? rate, int? feeSat) {
    return switch (spend) {
      SpendOptionsNone() || SpendOptionsFixed() => const SizedBox.shrink(),
      SpendFeesLoading() => BullDetailsTableItem(
        label: context.loc.sendReviewFees,
        mutedLabel: true,
      ),
      SpendFeesUnavailable() => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullNotice(
              body: labels.feesUnavailable,
              tone: BullNoticeTone.error,
            ),
            const Gap(8),
            BullButton.secondary(
              label: context.loc.retry,
              uppercase: true,
              onPressed: () => onEvent(const SpendRetryPressed()),
            ),
          ],
        ),
      ),
      final SpendOptionsReady ready => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (feeSat != null)
            _feeRow(
              context,
              feeSat,
              rate,
              estimated: payjoinOffered && ready.payjoin,
            ),
        ],
      ),
    };
  }

  /// The payjoin switch, under the order's total ("You send"): it changes
  /// how that amount is sent.
  /// Null rather than an empty widget: the review's table would draw a
  /// divider for it.
  Widget? get payjoin => payjoinOffered && spend is SpendOptionsReady
      ? _PayjoinSwitch(this)
      : null;

  /// "Advanced settings", as Send names the same sheet, as a link under the
  /// order's summary (prototype `ex-sell-pay`): how the bitcoin is sent, not what the order is, so it
  /// stays out of its rows. Null while there are no options to change.
  Widget? get links =>
      spend is SpendOptionsReady ? _SpendOptionsLinks(this) : null;

  Widget _feeRow(
    BuildContext context,
    int feeSat,
    (String, String)? rate, {
    required bool estimated,
  }) {
    final hidden =
        BullAmountScope.maybeOf(context)?.snapshot.hideAmounts == true;
    final value = hidden
        ? BullUiLocalizations.of(context).amountHidden
        : bullSignedAmount(
            FormatAmount.sats(feeSat),
            feeSat == 0 ? BullAmountSign.none : BullAmountSign.debit,
          );
    final display = estimated && !hidden ? '≈ $value' : value;
    final label = context.loc.sendReviewFees;
    final unit = BitcoinUnit.sats.code;
    final magnitude = bullSignedAmount(
      FormatAmount.satsMagnitude(feeSat),
      feeSat == 0 ? BullAmountSign.none : BullAmountSign.debit,
    );
    final amountWidget = hidden || estimated
        ? null
        : BullAmountText(
            amount: magnitude,
            unit: unit,
            textAlign: TextAlign.end,
            semanticsLabel: value,
          );
    return BullDetailsTableItem(
      label: label,
      mutedLabel: true,
      displayWidget: BullTextLink(
        text: display,
        textWidget: amountWidget,
        textAlign: TextAlign.end,
        semanticsLabel: '$label: $display',
        onTap: () => BullBottomSheet.show<void>(
          context: context,
          child: BullFeeSheet(
            title: labels.networkFees,
            rows: const [],
            afterTotal: [
              if (rate != null) BullFeeLine(label: rate.$1, value: rate.$2),
            ],
            total: BullFeeLine(
              label: labels.networkFees,
              value: display,
              valueWidget: amountWidget,
            ),
            explanation: '',
          ),
        ),
      ),
    );
  }

  /// Send's settings sheet (prototype `s-adv`): the network fee, RBF and the
  /// coins, each applied as it is chosen.
  Future<void> _openFees(BuildContext context) => BullBottomSheet.show<void>(
    context: context,
    avoidKeyboard: true,
    child: _FeeOptionsSheet(section: this),
  );
}

class _PayjoinSwitch extends StatelessWidget {
  const _PayjoinSwitch(this.section);

  final SpendOptionsSection section;

  @override
  Widget build(BuildContext context) {
    final spend = section.spend;
    if (!section.payjoinOffered || spend is! SpendOptionsReady) {
      return const SizedBox.shrink();
    }
    return BullSwitchField(
      label: context.loc.payjoinUseToggle,
      value: spend.payjoin,
      onChanged: (enabled) =>
          section.onEvent(SpendPayjoinChanged(enabled: enabled)),
    );
  }
}

class _SpendOptionsLinks extends StatelessWidget {
  const _SpendOptionsLinks(this.section);

  final SpendOptionsSection section;

  @override
  Widget build(BuildContext context) {
    final spend = section.spend;
    if (spend is! SpendOptionsReady) return const SizedBox.shrink();
    final labels = section.labels;
    final priority = feeSelectionRowLabel(
      context,
      ui: FeeUi.standard,
      selection: spend.selection,
      customFee: spend.customFee,
      fastestLabel: labels.fastest,
    );
    return Center(
      child: BullTextLink(
        text: labels.advancedSettings,
        bold: true,
        uppercase: true,
        semanticsLabel:
            '${labels.advancedSettings}, ${labels.feePriority}: ${priority.label}',
        onTap: () => unawaited(section._openFees(context)),
      ),
    );
  }
}

/// Send's settings sheet over the spend options (prototype `s-adv`): the
/// network fee presets apply as they are picked, Custom opens Send's custom
/// fee page above the sheet (prototype `s-custom`), then RBF and the coins.
/// The words the fee times and rates are said in, from the fees catalog.
typedef _FeeCopy = ({
  String fast,
  String medium,
  String hours,
  String satsPerVb,
});

class _FeeOptionsSheet extends StatefulWidget {
  const _FeeOptionsSheet({required this.section});

  final SpendOptionsSection section;

  @override
  State<_FeeOptionsSheet> createState() => _FeeOptionsSheetState();
}

class _FeeOptionsSheetState extends State<_FeeOptionsSheet> {
  // The custom fee being typed: armed on the options while it is valid,
  // rolled back unless "Use this fee" applies it.
  var _mode = FeeInputMode.rate;
  var _raw = '';
  var _armed = false;
  int? _previewSize;
  var _previewSelection = FeeSelection.fastest;
  Timer? _timer;

  SpendOptionsSection get _section => widget.section;

  void _send(SpendOptionsEvent event) => _section.onEvent(event);

  @override
  void initState() {
    super.initState();
    _send(const SpendPresetPreviewsRequested());
  }

  @override
  void dispose() {
    _cancelDraft();
    super.dispose();
  }

  void _cancelDraft() {
    _timer?.cancel();
    if (!_armed) return;
    _send(const SpendCustomFeeDisarmed());
    _armed = false;
  }

  /// "~10 min", "10-30 minutes" or "hours" for [satPerKwu] against the
  /// presets, as Send says it.
  String _time(_FeeCopy copy, FeeOptions fees, int? satPerKwu) {
    int? rate(NetworkFee fee) => fee is RelativeFee ? fee.satPerKwu : null;
    if (satPerKwu == null) return '';
    if (rate(fees.fastest) case final fastest? when satPerKwu >= fastest) {
      return copy.fast;
    }
    if (rate(fees.economic) case final economic? when satPerKwu >= economic) {
      return copy.medium;
    }
    return copy.hours;
  }

  /// [sats] in fiat, formatted as the review formats fiat (C$1.23).
  String _fiat(int sats) => switch (_section.exchangeRate) {
    null => '',
    final rate =>
      '≈ ${exchangeDetailsFiat(context, sats / 100000000 * rate, _section.fiatCurrency)}',
  };

  /// The picked fee's time, rate and sats under the choices.
  String _detail(_FeeCopy copy, SpendOptionsReady state) {
    final slot = state.previews.slotFor(state.selection);
    final fee = switch (state.selection) {
      FeeSelection.fastest => state.fees.fastest,
      FeeSelection.economic => state.fees.economic,
      FeeSelection.slow => state.fees.slow,
      FeeSelection.custom => state.customFee,
    };
    final feeSat = slot.feeSat;
    final size = slot.txSize ?? state.txSize;
    final satPerKwu = switch (fee) {
      RelativeFee(:final satPerKwu) => satPerKwu,
      AbsoluteFee(:final sats) when size > 0 => (sats * 250 / size).round(),
      _ => null,
    };
    final rate = satPerKwu == null
        ? null
        : (satPerKwu / 250)
              .toStringAsFixed(3)
              .replaceFirst(RegExp(r'\.?0+$'), '');
    final hidden =
        BullAmountScope.maybeOf(context)?.snapshot.hideAmounts == true;
    return [
      _time(copy, state.fees, satPerKwu),
      if (rate != null) '$rate ${copy.satsPerVb}',
      if (feeSat != null)
        hidden
            ? BullUiLocalizations.of(context).amountHidden
            : FormatAmount.sats(feeSat),
    ].where((part) => part.isNotEmpty).join(' · ');
  }

  void _openCustom(BuildContext sheetContext, SpendOptionsReady state) {
    _previewSelection = state.selection;
    _previewSize =
        state.previews.slotFor(state.selection).txSize ?? state.txSize;
    final fee = state.customFee;
    _raw = switch (fee) {
      AbsoluteFee(:final sats) => '$sats',
      RelativeFee() => '${fee.satPerVbyte}',
      null => '',
    };
    _mode = fee is AbsoluteFee ? FeeInputMode.total : FeeInputMode.rate;
    unawaited(
      Navigator.of(sheetContext)
          .push<void>(
            MaterialPageRoute(
              builder: (_) => StatefulBuilder(
                builder: (pageContext, setPage) =>
                    StreamBuilder<SpendOptionsState>(
                      stream: _section.changes,
                      initialData: _section.current(),
                      builder: (_, snapshot) => switch (snapshot.data) {
                        final SpendOptionsReady ready => _customPage(
                          pageContext,
                          setPage,
                          ready,
                        ),
                        _ => const SizedBox.shrink(),
                      },
                    ),
              ),
            ),
          )
          .then((_) => _cancelDraft()),
    );
  }

  Widget _customPage(
    BuildContext pageContext,
    StateSetter setPage,
    SpendOptionsReady state,
  ) {
    final copy = feesCopy(Localizations.localeOf(context).toLanguageTag());
    final _FeeCopy times = (
      fast: copy.sendFeeTimeFast,
      medium: copy.sendEstimatedDelivery10to30Minutes,
      hours: copy.sendEstimatedDeliveryHours,
      satsPerVb: copy.sendSatsPerVB,
    );
    _previewSize =
        (_armed ? state.previews.custom.txSize : null) ??
        state.previews.slotFor(_previewSelection).txSize ??
        _previewSize;
    FeeEvaluation evaluate(String text) => const CustomFeePolicy().evaluate(
      text: text,
      mode: _mode,
      minRelaySatPerKwu: state.fees.minRelay.satPerKwu,
      vsize: _previewSize,
    );
    NetworkFee? native(FeeEvaluation result) =>
        switch ((result.relativeSatPerKwu, result.absoluteSats)) {
          (final rate?, _) => NetworkFee.relativeSatPerKwu(rate),
          (_, final total?) => NetworkFee.absolute(total),
          _ => null,
        };
    final evaluation = evaluate(_raw);
    final rateMode = _mode == FeeInputMode.rate;
    final error = switch (evaluation.error) {
      null || FeeInputError.incomplete => null,
      FeeInputError.belowMinimum =>
        rateMode
            ? copy.sendCustomMinimumRate(evaluation.minimumRate)
            : copy.sendCustomMinimumTotal(
                '${evaluation.minimumTotalSats}',
                evaluation.minimumRate,
              ),
      FeeInputError.sizeUnavailable => copy.sendCustomSizeUnavailable,
      _ => copy.sendCustomInvalid,
    };
    // ≈ fiat · the other unit · how long it takes, like the presets.
    final feeSats = rateMode
        ? evaluation.estimatedSats?.toInt()
        : evaluation.absoluteSats;
    final effectiveSatPerKwu = rateMode
        ? evaluation.relativeSatPerKwu
        : switch ((evaluation.absoluteSats, _previewSize)) {
            (final sats?, final size?) when size > 0 =>
              (sats * 250 / size).round(),
            _ => null,
          };
    final help = [
      if (feeSats case final sats?) _fiat(sats),
      if (rateMode && feeSats != null)
        '≈ $feeSats ${copy.sendSats}'
      else if (!rateMode && evaluation.effectiveRate != null)
        '${evaluation.effectiveRateIsApproximate ? '≈ ' : ''}'
            '${evaluation.effectiveRate} ${copy.sendSatsPerVB}',
      _time(times, state.fees, effectiveSatPerKwu),
    ].where((part) => part.isNotEmpty).join(' · ');
    return CustomFeeEditor(
      title: copy.sendCustomFee,
      switchLabel: rateMode
          ? copy.sendCustomTotalMode
          : copy.sendCustomRateMode,
      value: _raw,
      unit: rateMode ? copy.sendSatsPerVB : copy.sendSats,
      help: help,
      doneLabel: copy.doneButton,
      useLabel: copy.sendUseThisFee,
      error: error,
      warning: evaluation.warnSubOne ? copy.sendCustomSubOne : null,
      onSwitchMode: () {
        _cancelDraft();
        setPage(() {
          _mode = rateMode ? FeeInputMode.total : FeeInputMode.rate;
          _raw = '';
        });
      },
      onChanged: (value) {
        _timer?.cancel();
        setPage(() => _raw = value);
        final fee = native(evaluate(value));
        if (fee == null || !evaluate(value).isValid) {
          _cancelDraft();
          return;
        }
        _send(SpendCustomFeeArmed(fee));
        _armed = true;
        _timer = Timer(
          const Duration(milliseconds: 250),
          () => _send(SpendCustomPreviewRequested(fee)),
        );
      },
      onBack: () {
        _cancelDraft();
        Navigator.pop(pageContext);
      },
      onSubmit: evaluation.isValid
          ? (submitted) {
              final result = evaluate(submitted);
              final fee = native(result);
              if (!result.isValid || fee == null) return;
              _timer?.cancel();
              // Applied now: the sheet shows it picked.
              _send(SpendCustomFeeArmed(fee));
              _send(const SpendCustomFeeFinalized());
              _armed = false;
              Navigator.pop(pageContext);
            }
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final labels = _section.labels;
    return StreamBuilder<SpendOptionsState>(
      stream: _section.changes,
      initialData: _section.current(),
      builder: (sheetContext, snapshot) {
        final state = snapshot.data;
        if (state is! SpendOptionsReady) return const SizedBox.shrink();
        final copy = feesCopy(Localizations.localeOf(context).toLanguageTag());
        final _FeeCopy times = (
          fast: copy.sendFeeTimeFast,
          medium: copy.sendEstimatedDelivery10to30Minutes,
          hours: copy.sendEstimatedDeliveryHours,
          satsPerVb: copy.sendSatsPerVB,
        );
        void openCoins() {
          _send(const SpendCoinsRequested());
          unawaited(
            BullBottomSheet.show<void>(
              context: sheetContext,
              child: _CoinsSheet(
                changes: _section.changes,
                current: _section.current,
                amountSat: _section.amountSat,
                exchangeRate: _section.exchangeRate,
                fiatCurrency: _section.fiatCurrency,
                onEvent: _section.onEvent,
              ),
            ),
          );
        }

        return FeeSettingsSheet(
          title: labels.advancedSettings,
          closeLabel: context.loc.closeDialogButton,
          feeLabel: copy.sendNetworkFees,
          feeChoices: {
            FeeSelection.fastest: copy.sendFastFee,
            FeeSelection.economic: copy.sendEconomyFee,
            FeeSelection.slow: copy.feePrioritySlow,
            FeeSelection.custom: copy.sendFeeCustom,
          },
          selectedFee: state.selection,
          feeDetail: Text(
            _detail(times, state),
            style: context.bullType.caption.copyWith(
              color: context.bull.textMuted,
            ),
          ),
          editLabel: copy.sendEdit,
          rbfLabel: labels.replaceByFee,
          replaceByFee: state.replaceByFee,
          multipleLabel: '',
          multipleRecipients: false,
          showMultipleRecipients: false,
          onMultipleRecipients: null,
          coinsLabel: labels.selectCoins,
          onClose: () => Navigator.pop(sheetContext),
          onFeeSelected: (selection) => selection == FeeSelection.custom
              ? _openCustom(sheetContext, state)
              : _send(SpendFeePicked(selection)),
          onReplaceByFee: (enabled) => _send(SpendRbfChanged(enabled: enabled)),
          onCoins: openCoins,
          onCustomFeeEdit: state.selection == FeeSelection.custom
              ? () => _openCustom(sheetContext, state)
              : null,
        );
      },
    );
  }
}

/// The wallet's spendable coins (frozen ones hidden) to pick by hand; while
/// they load a loading line, a failed read says so with Retry.
class _CoinsSheet extends StatelessWidget {
  const _CoinsSheet({
    required this.changes,
    required this.current,
    required this.amountSat,
    required this.exchangeRate,
    required this.fiatCurrency,
    required this.onEvent,
  });

  final Stream<SpendOptionsState> changes;
  final SpendOptionsState Function() current;
  final int amountSat;
  final double? exchangeRate;
  final String fiatCurrency;
  final void Function(SpendOptionsEvent event) onEvent;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<SpendOptionsState>(
      stream: changes,
      initialData: current(),
      builder: (context, snapshot) {
        final state = snapshot.data;
        if (state is! SpendOptionsReady) return const SizedBox.shrink();
        return switch (state.coins) {
          SpendCoinsLoaded(:final coins) => payinCoinSelection(
            context: context,
            bitcoinUnit: BitcoinUnit.sats,
            exchangeRate: exchangeRate,
            fiatCurrency: fiatCurrency,
            utxos: coins,
            initialSelectedUtxos: state.selected,
            amountToSendSat: amountSat,
            onDone: (picked) => onEvent(SpendCoinsPicked(picked)),
          ),
          SpendCoinsUnavailable() => Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  context.loc.exchangePayinCoinsUnavailable,
                  textAlign: TextAlign.center,
                  style: context.bullType.body.copyWith(
                    color: context.appColors.error,
                  ),
                ),
                const Gap(16),
                BullButton.secondary(
                  label: context.loc.retry,
                  uppercase: true,
                  onPressed: () => onEvent(const SpendCoinsRequested()),
                ),
              ],
            ),
          ),
          SpendCoinsNotLoaded() || SpendCoinsLoading() => const Column(
            mainAxisSize: MainAxisSize.min,
            children: [BullFadingLinearProgress(trigger: true), Gap(96)],
          ),
        };
      },
    );
  }
}

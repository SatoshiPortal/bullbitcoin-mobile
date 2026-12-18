part of 'send_view.dart';

/// Owns ephemeral mono UI state; transaction intent remains in SendCubit.
final class _SendPaymentSession {
  _SendPaymentSession(this.cubit, this.confirm, this.recipientList)
    : amountController = TextEditingController(text: cubit.state.amount),
      fixedAmountController = TextEditingController(
        text: '${cubit.state.effectiveAmountSat}',
      ),
      unit = ValueNotifier(cubit.state.bitcoinUnit ?? BitcoinUnit.btc);
  final SendCubit cubit;
  final Future<void> Function() confirm;

  /// The Multiple recipients switch of the current payment: its value, and a
  /// handler that confirms before clearing a request or removing recipients,
  /// or null when a recipient list is unavailable.
  final ({bool value, ValueChanged<bool>? onChanged}) Function(SendState)
  recipientList;
  final TextEditingController amountController;

  /// Holds, in sats, the amount an invoice sets: shown in the same field as a
  /// typed amount, read-only.
  final TextEditingController fixedAmountController;
  final FocusNode amountFocus = FocusNode();
  final ValueNotifier<BitcoinUnit> unit;
  int _inputRevision = 0;
  bool _openingCoins = false;
  bool _disposed = false;
  bool _initializedUnit = false;
  String _canonicalText = '';

  void dispose() {
    _disposed = true;
    _inputRevision++;
    amountController.dispose();
    fixedAmountController.dispose();
    amountFocus.dispose();
    unit.dispose();
  }

  bool supports(SendState state) {
    final fixedInvoice =
        state.paymentRequest is Bolt11PaymentRequest &&
        state.hasFixedRequestAmount;
    if (fixedInvoice) {
      return !cubit.isSpMode &&
          !state.isSweep &&
          !state.usesSelectedInputsOnly &&
          !state.hasMultipleRecipients &&
          (state.step == SendStep.address || state.step == SendStep.amount);
    }
    if (cubit.isSpMode ||
        state.isSweep ||
        state.usesSelectedInputsOnly ||
        state.hasMultipleRecipients ||
        state.hasFixedRequestAmount ||
        state.selectedWallet?.isHardwareWallet == true ||
        state.selectedWallet?.signsLocally == false ||
        state.isPayjoinAvailable) {
      return false;
    }
    final request = state.paymentRequest;
    final liquidRequest = _isLiquidRequest(request);
    if (state.step == SendStep.address && liquidRequest) return true;
    if (state.selectedWallet?.isLiquid == true) {
      return state.sendType == SendType.liquid && liquidRequest;
    }
    return request == null ||
        const BitcoinRecipientListPolicy().isPlainAddress(request);
  }

  static bool _isLiquidRequest(PaymentRequest? request) =>
      request is LiquidPaymentRequest ||
      (request is Bip21PaymentRequest &&
          request.network is chains.LiquidNetwork);

  /// Liquid has no Advanced settings: its fee is fixed, and its coins are
  /// chosen from Coins before opening Send. Once a wallet is chosen, the
  /// wallet decides: a Bitcoin wallet paying a Liquid address funds a swap
  /// with a Bitcoin transaction, whose fee is chosen as usual.
  static bool isLiquidPayment(SendState state) =>
      switch (state.selectedWallet) {
        final wallet? => wallet.isLiquid,
        null => _isLiquidRequest(state.paymentRequest),
      };

  bool supportsLiquidReview(SendState state) =>
      _isPlainLiquidPayment(state, spMode: cubit.isSpMode);

  /// Several recipients paid by a wallet that signs here confirm on the same
  /// review. Hardware wallets and coin control keep the classic screen.
  bool supportsMultipleReview(SendState state) =>
      !cubit.isSpMode &&
      state.hasMultipleRecipients &&
      state.selectedWallet?.isLiquid == false &&
      state.selectedWallet?.signsLocally == true &&
      state.selectedWallet?.isHardwareWallet == false &&
      state.selectedUtxos.isEmpty &&
      !state.usesSelectedInputsOnly &&
      !state.isSweep;

  void update(SendState state) {
    final fixed = '${state.effectiveAmountSat}';
    if (state.hasFixedRequestAmount && fixedAmountController.text != fixed) {
      fixedAmountController.text = fixed;
    }
    if (_canonicalText == state.amount) return;
    _canonicalText = state.amount;
    amountController.value = TextEditingValue(
      text: state.amount,
      selection: TextSelection.collapsed(offset: state.amount.length),
    );
  }

  /// A pasted or typed recipient stays on the recipient step, so Advanced
  /// settings remain reachable; Continue moves to the amount.
  Future<void> input(String text) {
    _inputRevision++;
    return cubit.onChangedText(text);
  }

  /// Confirms the recipient entered on the recipient step.
  Future<void> confirmRecipient() => _toAmount(++_inputRevision);

  Future<void> _toAmount(int revision) async {
    await cubit.continueOnAddressConfirmed();
    if (_disposed ||
        revision != _inputRevision ||
        cubit.state.step != SendStep.amount) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_disposed && revision == _inputRevision) amountFocus.requestFocus();
    });
  }

  /// A scanned recipient stays on the recipient step, like a pasted one.
  Future<void> scan(String raw) {
    _inputRevision++;
    return cubit.onScannedPaymentRequest(raw);
  }

  void edit() {
    _inputRevision++;
    amountFocus.unfocus();
    cubit.backClicked();
  }

  List<BullAmountCurrency> amountCurrencies(SendState state) => [
    for (final currency in SupportedCurrency.values)
      BullAmountCurrency(
        code: currency.code,
        decimals: currency.decimals,
        price: state.amountQuotes[currency]?.fiatAmount,
        priceAt: state.amountQuotes[currency]?.fetchedAt,
      ),
  ];

  String feeName(BuildContext context, FeeSelection selection) =>
      switch (selection) {
        FeeSelection.fastest => context.loc.sendFastFee,
        FeeSelection.economic => context.loc.sendEconomyFee,
        FeeSelection.slow => context.loc.feePrioritySlow,
        FeeSelection.custom => context.loc.sendFeeCustom,
      };

  /// How long a custom fee takes, read against the current presets.
  String customFeeTime(BuildContext context, SendState state, int? satPerKwu) {
    final presets = state.bitcoinFeesList;
    if (presets == null || satPerKwu == null) return '';
    int? rate(NetworkFee fee) => fee is RelativeFee ? fee.satPerKwu : null;
    if (rate(presets.fastest) case final fastest? when satPerKwu >= fastest) {
      return context.loc.sendFeeTimeFast;
    }
    if (rate(presets.economic) case final economic?
        when satPerKwu >= economic) {
      return context.loc.sendEstimatedDelivery10to30Minutes;
    }
    return context.loc.sendEstimatedDeliveryHours;
  }

  String feeTime(BuildContext context, FeeSelection selection) =>
      switch (selection) {
        FeeSelection.fastest => context.loc.sendFeeTimeFast,
        FeeSelection.economic => context.loc.sendEstimatedDelivery10to30Minutes,
        FeeSelection.slow => context.loc.sendEstimatedDeliveryHours,
        FeeSelection.custom => '',
      };

  Widget money(
    BuildContext context,
    int sats, {
    TextStyle? style,
    bool negative = false,
  }) => ValueListenableBuilder<BitcoinUnit>(
    valueListenable: unit,
    builder: (_, value, _) => sendBalanceValue(
      '${negative ? '− ' : ''}${value == BitcoinUnit.sats ? FormatAmount.sats(sats) : '${Sats.fromInt(sats).toBitcoinText(value)} ${value.code}'}',
      style ?? context.bullType.body,
      () => unit.value = value == BitcoinUnit.btc
          ? BitcoinUnit.sats
          : BitcoinUnit.btc,
    ),
  );

  String fiat(SendState state, int sats) {
    final rate = state.exchangeRate;
    return rate == null
        ? ''
        : '≈ ${(sats / 100000000 * rate).toStringAsFixed(2)} ${state.fiatCurrencyCode}';
  }

  Widget build(BuildContext context, SendState state) {
    if (!_initializedUnit) {
      unit.value =
          state.bitcoinUnit ??
          BullAmountScope.maybeOf(context)?.snapshot.unit ??
          BitcoinUnit.btc;
      _initializedUnit = true;
    }
    if (state.step == SendStep.confirm || state.step == SendStep.sending) {
      return review(context, state);
    }
    final ready = state.step == SendStep.amount;
    final fixedInvoice =
        state.paymentRequest is Bolt11PaymentRequest &&
        state.hasFixedRequestAmount;
    final busy =
        state.loadingBestWallet ||
        state.buildingTransaction ||
        state.amountConfirmedClicked ||
        state.creatingSwap;
    final eligible = fixedInvoice
        ? const FixedAmountWalletChoicePolicy()
              .eligibleWallets(
                state.paymentRequest as Bolt11PaymentRequest,
                state.wallets,
              )
              .where((source) => !source.isHardwareWallet)
              .toList()
        : <SendSource>[];
    final wallet = state.selectedWallet;
    final canonical =
        BitcoinUnit.values
            .where((v) => v.code == state.inputAmountCurrencyCode)
            .firstOrNull ??
        BitcoinUnit.btc;
    return SendPaymentPage(
      title: context.loc.sendTitle,
      recipientLabel: context.loc.sendTo,
      recipient: ready
          ? sendRecipientSummary(
              address: AddressViewer(
                state.paymentRequestAddress,
                clipboardText: state.copiedRawPaymentRequest,
                style: context.bullType.body,
              ),
              editLabel: context.loc.sendEdit,
              onEdit: busy ? null : edit,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AddressField(onInput: input, onScanned: scan, showLabel: false),
                if (fixedInvoice &&
                    state.failure != null &&
                    state.failure is! SendInvalidPaymentRequestFailure)
                  Semantics(
                    liveRegion: true,
                    child: const AddressErrorSection(),
                  ),
              ],
            ),
      amountLabel: context.loc.sendAmount,
      // The invoice sets the amount: the same field as a typed one, locked.
      amount: fixedInvoice
          ? sendFixedAmountField(
              context,
              ValueListenableBuilder<BitcoinUnit>(
                valueListenable: unit,
                builder: (_, displayUnit, _) => sendAmountField(
                  readOnly: true,
                  canonicalUnit: BitcoinUnit.sats,
                  bitcoinDisplayUnit: displayUnit,
                  onBitcoinUnitChanged: (value) => unit.value = value,
                  amountController: fixedAmountController,
                  defaultCurrencyCode: state.fiatCurrencyCode,
                  currencies: amountCurrencies(state),
                  isLiquid: wallet?.isLiquid == true,
                  error: state.failure?.toTranslated(
                    context,
                    formattedFrozenBalance: state.frozenBalanceHint,
                  ),
                ),
              ),
              context.loc.sendAmountSetByRequest,
            )
          : ValueListenableBuilder<BitcoinUnit>(
              valueListenable: unit,
              builder: (_, displayUnit, _) => sendAmountField(
                canonicalUnit: canonical,
                bitcoinDisplayUnit: displayUnit,
                onBitcoinUnitChanged: (value) => unit.value = value,
                amountController: amountController,
                focusNode: amountFocus,
                defaultCurrencyCode: state.fiatCurrencyCode,
                currencies: amountCurrencies(state),
                onEntryChanged: (entry) => cubit.amountEntryChanged(
                  sats: entry.sats,
                  currencyCode: entry.currencyCode,
                  text: entry.text,
                  rate: entry.price,
                  quotedAt: entry.priceAt,
                  isValid: entry.isValid,
                  isEdit: entry.isEdit,
                ),
                isLiquid: wallet?.isLiquid == true,
                isMax: state.isMaxSend,
                maxLoading:
                    state.isMaxSend && cubit.preparedMaxAmountSat == null,
                maxAmountSat: switch (cubit.preparedMaxAmountSat) {
                  final n? => BigInt.from(n),
                  null => null,
                },
                error: state.failure?.toTranslated(
                  context,
                  formattedFrozenBalance: state.frozenBalanceHint,
                ),
              ),
            ),
      // "49,999,984 available" (prototype `s-amount`), in the shown unit.
      balance: ValueListenableBuilder<BitcoinUnit>(
        valueListenable: unit,
        builder: (_, value, _) {
          final sats = state.maxAvailableBalanceSat;
          return Text(
            context.loc.sendAvailableAmount(
              value == BitcoinUnit.sats
                  ? FormatAmount.sats(sats)
                  : '${Sats.fromInt(sats).toBitcoinText(value)} ${value.code}',
            ),
          );
        },
      ),
      recipientSummary: ready ? recipientSummary(context, state) : null,
      fromLabel: context.loc.sendFrom,
      wallet: sendWalletPicker(
        context,
        caption: context.loc.sendFrom,
        value: wallet?.id,
        wallets: [
          for (final source in walletChoices(state))
            (
              id: source.id,
              label: source.displayLabel(context),
              liquid: source.isLiquid,
            ),
        ],
        onChanged:
            ready &&
                !busy &&
                (!fixedInvoice ||
                    eligible.length > 1 ||
                    (eligible.length == 1 && eligible.single.id != wallet?.id))
            ? selectWallet
            : null,
      ),
      maxLabel: context.loc.swapMax,
      settingsLabel: context.loc.sendAdvancedSettings,
      settingsSummary: context.loc.sendAdvancedSettingsSummary,
      myWalletLabel: context.loc.sendToOneOfMyWallets,
      onMyWallet: cubit.isSpMode || state.wallets.isEmpty
          ? null
          : () => ownWallet(context),
      extra: state.consolidationRequired && wallet != null
          ? BullNotice(
              body: context.loc.consolidationRequiredTitle,
              tone: BullNoticeTone.warning,
              onTap: () => context.pushNamed(
                ConsolidationRoute.consolidation.name,
                pathParameters: {'walletId': wallet.id},
              ),
            )
          : null,
      continueLabel: ready ? context.loc.sendNext : context.loc.sendContinue,
      recipientReady: ready,
      isBusy: busy,
      showMax: !fixedInvoice,
      // Settings follow the recipient: none until a Bitcoin one is entered.
      showSettings:
          state.paymentRequest != null &&
          !fixedInvoice &&
          !isLiquidPayment(state),
      onBack: () {
        if (busy) return;
        if (ready) {
          edit();
        } else {
          context.pop();
        }
      },
      onSettings: () => settings(context),
      // A Lightning address fills in what its swap can pay; it has no
      // whole-balance drain to review.
      onMax: ready
          ? wallet?.isLiquid == true ||
                    state.paymentRequest is LnAddressPaymentRequest
                ? () => cubit.amountChanged(
                    amount: state.isMaxSend ? amountController.text : null,
                    isMax: !state.isMaxSend,
                  )
                : () => max(context)
          : null,
      onContinue: !ready
          ? (state.hasValidPaymentRequest && state.failure == null && !busy
                ? confirmRecipient
                : null)
          : state.effectiveAmountSat > 0 &&
                state.hasValidAmountEntry &&
                (fixedInvoice || state.failure == null) &&
                (!fixedInvoice ||
                    eligible.any((source) => source.id == wallet?.id)) &&
                !state.amountConfirmedClicked &&
                !state.creatingSwap &&
                !state.buildingTransaction
          ? () {
              amountFocus.unfocus();
              cubit.onAmountConfirmed();
            }
          : null,
    );
  }

  /// "To bcrt1qaq…ccyl": the recipient, shortened, in ink on a muted line.
  Widget recipientSummary(BuildContext context, SendState state) =>
      _sendRecipientSummary(context, state.paymentRequestAddress);

  /// The wallets the From dropdown offers: for a fixed-amount invoice, those
  /// that can pay it; otherwise every wallet the classic screen offers.
  List<SendSource> walletChoices(SendState state) {
    final request = state.paymentRequest;
    return request is Bolt11PaymentRequest && request.amountSat > 0
        ? const FixedAmountWalletChoicePolicy()
              .eligibleWallets(request, state.wallets)
              .where((source) => !source.isHardwareWallet)
              .toList()
        : state.selectableWallets;
  }

  Future<void> selectWallet(String id) async {
    amountFocus.unfocus();
    final request = cubit.state.paymentRequest;
    final selected = walletChoices(cubit.state)
        .where((source) => source.id == id)
        .firstOrNull;
    if (!_disposed &&
        selected != null &&
        !cubit.state.amountConfirmedClicked &&
        !cubit.state.creatingSwap &&
        cubit.state.step == SendStep.amount &&
        (request is! Bolt11PaymentRequest ||
            (cubit.state.paymentRequest == request &&
                const FixedAmountWalletChoicePolicy()
                    .eligibleWallets(request, cubit.state.wallets)
                    .any(
                      (source) =>
                          source.id == selected.id && !source.isHardwareWallet,
                    )))) {
      await cubit.updateSelectedWallet(selected);
    }
  }

  Future<void> max(BuildContext context) async {
    amountFocus.unfocus();
    final preview = await cubit.previewMonoMax();
    if (_disposed || !context.mounted) return;
    if (preview == null) {
      BullSnackBar.show(context, message: context.loc.sendPaymentChanged);
      return;
    }
    final walletName = cubit.state.selectedWallet?.displayLabel(context) ?? '';
    final selected = preview.selectedCoins;
    final protected = preview.protectedCoinsRemain;
    final value = context.bullType.label.copyWith(fontWeight: FontWeight.w700);
    final accepted = await BullBottomSheet.show<bool>(
      context: context,
      child: Builder(
        builder: (sheetContext) => SendWholeBalanceDialog(
          title: selected
              ? context.loc.sendSelectedCoinsTitle
              : protected
              ? context.loc.sendAvailableBalanceTitle
              : context.loc.sendWholeBalanceTitle,
          description: selected
              ? context.loc.sendSelectedCoinsDescription(walletName)
              : protected
              ? context.loc.sendAvailableBalanceDescription(walletName)
              : context.loc.sendWholeBalanceDescription(walletName),
          balanceLabel: selected
              ? context.loc.sendSelectedCoinsLabel
              : context.loc.sendBalance,
          balance: money(context, preview.availableSat, style: value),
          feeLabel:
              '${context.loc.sendNetworkFees} · ${feeName(context, cubit.state.selectedFeeOption)}',
          fee: money(context, preview.feeSat, negative: true, style: value),
          receivesLabel: context.loc.sendRecipientGets,
          receives: money(
            context,
            preview.recipientSat,
            style: context.bullType.subtitle.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          receivesEquivalent: switch (fiat(cubit.state, preview.recipientSat)) {
            '' => null,
            final text => text,
          },
          closeLabel: context.loc.sendClose,
          sendAllLabel: context.loc.sendAllAction,
          onClose: () => Navigator.pop(sheetContext, false),
          onSendAll: () => Navigator.pop(sheetContext, true),
        ),
      ),
    );
    if (!_disposed && accepted == true) {
      final applied = await cubit.acceptMonoMax(preview);
      if (!applied && context.mounted) {
        BullSnackBar.show(context, message: context.loc.sendPaymentChanged);
      }
    }
  }

  /// [multipleSwitch] false on the classic amount step, whose recipients are
  /// managed on its own recipient step.
  Future<void> settings(
    BuildContext context, {
    bool multipleSwitch = true,
  }) async {
    amountFocus.unfocus();
    cubit.requestPresetPreviews();
    var custom = false;
    var mode = SendFeeInputMode.rate;
    var raw = '';
    Timer? timer;
    var armed = false;
    int? previewSize;
    var previewSelection = cubit.state.selectedFeeOption;
    void cancelDraft() {
      timer?.cancel();
      if (!armed) return;
      cubit.disarmCustomFee();
      cubit.clearBitcoinFeePreviews();
      cubit.refreshMonoPreview();
      armed = false;
    }

    // Prototype `s-custom`: a page above the settings sheet. Back drops the
    // draft; "Use this fee" applies it and returns to the sheet.
    Widget customPage(
      BuildContext pageContext,
      StateSetter setPage,
      SendState state,
    ) {
      previewSize =
          (armed ? state.feePreviewCache.custom.txSize : null) ??
          state.feePreviewCache.slotFor(previewSelection).txSize ??
          previewSize;
      SendFeeEvaluation evaluate(String text) =>
          const SendCustomFeePolicy().evaluate(
            text: text,
            mode: mode,
            minRelaySatPerKwu: state.bitcoinFeesList?.minRelay.satPerKwu ?? 25,
            vsize: previewSize,
          );
      NetworkFee? native(SendFeeEvaluation result) =>
          switch ((result.relativeSatPerKwu, result.absoluteSats)) {
            (final rate?, _) => NetworkFee.relativeSatPerKwu(rate),
            (_, final total?) => NetworkFee.absolute(total),
            _ => null,
          };
      final evaluation = evaluate(raw);
      final error = switch (evaluation.error) {
        null || SendFeeInputError.incomplete => null,
        SendFeeInputError.belowMinimum =>
          mode == SendFeeInputMode.rate
              ? context.loc.sendCustomMinimumRate(evaluation.minimumRate)
              : context.loc.sendCustomMinimumTotal(
                  '${evaluation.minimumTotalSats}',
                  evaluation.minimumRate,
                ),
        SendFeeInputError.sizeUnavailable =>
          context.loc.sendCustomSizeUnavailable,
        _ => context.loc.sendCustomInvalid,
      };
      // ≈ fiat · the other unit · how long it takes, like the presets.
      final rateMode = mode == SendFeeInputMode.rate;
      final feeSats = rateMode
          ? evaluation.estimatedSats?.toInt()
          : evaluation.absoluteSats;
      final effectiveSatPerKwu = rateMode
          ? evaluation.relativeSatPerKwu
          : switch ((evaluation.absoluteSats, previewSize)) {
              (final sats?, final size?) when size > 0 =>
                (sats * 250 / size).round(),
              _ => null,
            };
      final help = [
        if (feeSats case final sats?) fiat(state, sats),
        if (rateMode && feeSats != null)
          '≈ $feeSats ${context.loc.sendSats}'
        else if (!rateMode && evaluation.effectiveRate != null)
          '${evaluation.effectiveRateIsApproximate ? '≈ ' : ''}${evaluation.effectiveRate} ${context.loc.sendSatsPerVB}',
        customFeeTime(context, state, effectiveSatPerKwu),
      ].where((s) => s.isNotEmpty).join(' · ');
      return SendCustomFeeEditor(
        title: context.loc.sendCustomFee,
        switchLabel: mode == SendFeeInputMode.rate
            ? context.loc.sendCustomTotalMode
            : context.loc.sendCustomRateMode,
        value: raw,
        unit: mode == SendFeeInputMode.rate
            ? context.loc.sendSatsPerVB
            : context.loc.sendSats,
        help: help,
        doneLabel: context.loc.sendDone,
        useLabel: context.loc.sendUseThisFee,
        error: error,
        warning: evaluation.warnSubOne ? context.loc.sendCustomSubOne : null,
        onSwitchMode: () {
          cancelDraft();
          setPage(() {
            mode = mode == SendFeeInputMode.rate
                ? SendFeeInputMode.total
                : SendFeeInputMode.rate;
            raw = '';
          });
        },
        onChanged: (value) {
          timer?.cancel();
          setPage(() => raw = value);
          final result = evaluate(value);
          final fee = native(result);
          if (result.isValid && fee != null) {
            cubit.armCustomFee(fee);
            armed = true;
            timer = Timer(
              const Duration(milliseconds: 250),
              () => cubit.requestCustomFeePreview(fee),
            );
          } else {
            cancelDraft();
          }
        },
        onBack: () {
          cancelDraft();
          Navigator.pop(pageContext);
        },
        onSubmit: evaluation.isValid
            ? (submitted) {
                final current = const SendCustomFeePolicy().evaluate(
                  text: submitted,
                  mode: mode,
                  minRelaySatPerKwu:
                      cubit.state.bitcoinFeesList?.minRelay.satPerKwu ?? 25,
                  vsize:
                      cubit.state.feePreviewCache.custom.txSize ?? previewSize,
                );
                final fee = native(current);
                if (!current.isValid || fee == null) return;
                timer?.cancel();
                // An unchanged editor can still have an older Custom PSBT.
                cubit.armCustomFee(fee);
                armed = false;
                cubit.customFeesChanged(fee);
                Navigator.pop(pageContext);
              }
            : null,
      );
    }

    final openCoins = await BullBottomSheet.show<bool>(
      context: context,
      avoidKeyboard: true,
      child: StatefulBuilder(
        builder: (sheetContext, setLocal) => BlocBuilder<SendCubit, SendState>(
          bloc: cubit,
          builder: (_, state) {
            void openCustom() {
              previewSelection = state.selectedFeeOption;
              previewSize =
                  state.feePreviewCache
                      .slotFor(state.selectedFeeOption)
                      .txSize ??
                  state.bitcoinTxSize;
              final fee = state.selectedFee;
              raw = fee is AbsoluteFee
                  ? fee.sats.toString()
                  : fee is RelativeFee
                  ? fee.satPerVbyte.toString()
                  : '';
              mode = fee is AbsoluteFee
                  ? SendFeeInputMode.total
                  : SendFeeInputMode.rate;
              custom = true;
              Navigator.of(sheetContext)
                  .push<void>(
                    MaterialPageRoute(
                      builder: (_) => StatefulBuilder(
                        builder: (pageContext, setPage) =>
                            BlocBuilder<SendCubit, SendState>(
                              bloc: cubit,
                              builder: (_, state) =>
                                  customPage(pageContext, setPage, state),
                            ),
                      ),
                    ),
                  )
                  .then((_) {
                    cancelDraft();
                    custom = false;
                  });
            }

            {
              final real =
                  state.feePreviewCache
                      .slotFor(state.selectedFeeOption)
                      .feeSat ??
                  state.absoluteFees;
              final detail = feeDescription(context, state);
              final caption = context.bullType.caption.copyWith(
                color: context.bull.textMuted,
              );
              return SendPaymentSettings(
                multipleCaption: context.loc.sendMultipleRecipientsCaption,
                coinsCaption: context.loc.sendCoinsInsteadCaption,
                title: context.loc.sendAdvancedSettings,
                closeLabel: context.loc.sendClose,
                feeLabel: context.loc.sendNetworkFees,
                feeChoices: {
                  for (final fee in FeeSelection.values)
                    fee: feeName(context, fee),
                },
                selectedFee: state.selectedFeeOption,
                // "~10 min · 48 sats" as a muted caption (prototype `s-adv`).
                feeDetail: Wrap(
                  children: [
                    if (detail.isNotEmpty) Text(detail, style: caption),
                    if (real != null && detail.isNotEmpty)
                      Text(' · ', style: caption),
                    if (real != null) money(context, real, style: caption),
                  ],
                ),
                editLabel: context.loc.sendEdit,
                rbfLabel: context.loc.sendReplaceByFeeActivated,
                replaceByFee: state.replaceByFee,
                multipleLabel: context.loc.sendMultipleRecipients,
                multipleRecipients: recipientList(state).value,
                showMultipleRecipients: multipleSwitch,
                coinsLabel: context.loc.sendCoinsInstead,
                onClose: () => Navigator.pop(sheetContext),
                onFeeSelected: (selection) {
                  if (selection == FeeSelection.custom) {
                    openCustom();
                  } else {
                    cubit.feeOptionSelected(selection);
                  }
                },
                onReplaceByFee: (value) => cubit.replaceByFeeChanged(value),
                onMultipleRecipients: switch (recipientList(state).onChanged) {
                  final handler? => (value) {
                    Navigator.pop(sheetContext);
                    // Recipients are managed on the recipient step.
                    if (value && cubit.state.step != SendStep.address) edit();
                    handler(value);
                  },
                  null => null,
                },
                // Before a wallet is picked, Coins opens for the user's Bitcoin
                // wallet, asking which one when there are several.
                onCoins:
                    state.selectedBitcoinWallet == null &&
                        coinsWallets(state).isEmpty
                    ? null
                    : () async {
                        if (_openingCoins) return;
                        _openingCoins = true;
                        try {
                          final leave = await confirmLeave(context);
                          if (leave && sheetContext.mounted) {
                            Navigator.pop(sheetContext, true);
                          }
                        } finally {
                          _openingCoins = false;
                        }
                      },
                onCustomFeeEdit: state.selectedFeeOption == FeeSelection.custom
                    ? openCustom
                    : null,
              );
            }
          },
        ),
      ),
    );
    timer?.cancel();
    if (custom && !_disposed) cancelDraft();
    if (openCoins == true && !_disposed && context.mounted) {
      final wallet =
          cubit.state.selectedBitcoinWallet ?? await chooseCoinsWallet(context);
      if (wallet != null && !_disposed && context.mounted) {
        SendPaymentUi.of(context).openCoins(context, wallet.key);
      }
    }
  }

  /// The Bitcoin wallets whose coins can pay the entered recipient: on its
  /// network, including a payment request that sets its own amount.
  List<SendSource> coinsWallets(SendState state) {
    final network = switch (state.paymentRequest) {
      Bip21PaymentRequest(network: final chains.BitcoinNetwork network) =>
        network,
      final request => const InternalRecipientPolicy().network(request),
    };
    return [
      for (final wallet in state.wallets)
        if (!wallet.isLiquid &&
            (network == null || wallet.network.env == network.env))
          wallet,
    ];
  }

  /// "Send to one of my wallets" (prototype `s-mywallet`): the chosen
  /// wallet's next address becomes the recipient. The user continues
  /// themselves, so Advanced settings stay reachable first.
  Future<void> ownWallet(BuildContext context) async {
    final selected = await _pickOwnWallet(context, cubit.state.wallets);
    if (selected == null || _disposed) return;
    await cubit.sendToOwnWallet(selected.id);
  }

  /// Returns the only Bitcoin wallet, or the one the user picks.
  Future<SendSource?> chooseCoinsWallet(BuildContext context) async {
    final wallets = coinsWallets(cubit.state);
    if (wallets.length < 2) return wallets.firstOrNull;
    return BullBottomSheet.show<SendSource>(
      context: context,
      child: Builder(
        builder: (sheetContext) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(BullSpacing.md),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    context.loc.sendCoinsInstead,
                    style: context.bullType.subtitle,
                  ),
                ),
                const Gap(BullSpacing.md),
                for (final wallet in wallets) ...[
                  BullBorderedTile(
                    onTap: () => Navigator.of(sheetContext).pop(wallet),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          wallet.displayLabel(context),
                          style: context.bullType.body.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        Text(
                          wallet.typeLabel(context),
                          style: context.bullType.label.copyWith(
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Gap(BullSpacing.xs),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Asked every time Send hands over to Coins (prototype `s-leave`).
  Future<bool> confirmLeave(BuildContext context) => BullConfirmDialog.show(
    context,
    title: context.loc.sendLeavePaymentTitle,
    message: context.loc.sendLeavePaymentDescription,
    confirmLabel: context.loc.sendOpenCoins,
    cancelLabel: context.loc.cancel,
  );

  String feeDescription(
    BuildContext context,
    SendState state, {
    bool confirmed = false,
  }) {
    final slot = state.feePreviewCache.slotFor(state.selectedFeeOption);
    final fee = state.selectedFee;
    final (feeSat, size) = confirmed
        ? (state.absoluteFees, state.bitcoinTxSize)
        : slot.feeSat != null && slot.txSize != null
        ? (slot.feeSat, slot.txSize)
        : (state.absoluteFees, state.bitcoinTxSize);
    final rate = !confirmed && fee is RelativeFee
        ? fee.satPerVbyte
        : feeSat != null && size != null && size > 0
        ? feeSat / size
        : null;
    final formatted = rate
        ?.toStringAsFixed(3)
        .replaceFirst(RegExp(r'\.?0+$'), '');
    return [
      feeTime(context, state.selectedFeeOption),
      if (formatted != null) '$formatted ${context.loc.sendSatsPerVB}',
    ].where((part) => part.isNotEmpty).join(' · ');
  }

  Widget review(
    BuildContext context,
    SendState state, {
    bool awaitingSwapFallback = false,
  }) {
    final sending = state.isSending || awaitingSwapFallback;
    final fee = state.absoluteFees;
    final feeDetail = state.selectedWallet?.isLiquid == true
        ? ''
        : [
            feeName(context, state.selectedFeeOption),
            feeDescription(context, state, confirmed: true),
          ].where((part) => part.isNotEmpty).join(' · ');
    return ValueListenableBuilder<BitcoinUnit>(
      valueListenable: unit,
      builder: (context, selectedUnit, _) {
        final review = SendReview(context, state, selectedUnit);
        return PaymentReviewPage(
          title: context.loc.sendTitle,
          hero: review.hero(
            onUnitTap: () {
              unit.value = selectedUnit == BitcoinUnit.btc
                  ? BitcoinUnit.sats
                  : BitcoinUnit.btc;
            },
          ),
          enteredDetail: review.enteredDetail,
          facts: review.facts(
            feeDetail: feeDetail.isEmpty ? null : feeDetail,
            showNote: true,
            onNote: state.step == SendStep.sending || awaitingSwapFallback
                ? null
                : () async {
                    // The note belongs to the payment this send is broadcasting.
                    if (cubit.state.step == SendStep.sending) return;
                    final note = await LabelEditor.label(
                      context,
                      title: context.loc.transactionNoteAddTitle,
                      initialValue: state.label.isEmpty ? null : state.label,
                      hint: context.loc.transactionNoteHint,
                      suggestionsFuture: cubit.fetchDistinctLabels(),
                      allowEmpty: true,
                    );
                    if (!_disposed && note != null) cubit.noteChanged(note);
                  },
          ),
          error: state.failure != null || state.hasUnknownPayjoinPublication
              ? const _SendError(reviewNotice: true)
              : null,
          warning: _ReviewWarnings(state: state),
          loadingLabel:
              (state.buildingTransaction || state.signingTransaction) &&
                  fee == null
              ? context.loc.txDetailsLoading
              : null,
          workingLabel: state.buildingTransaction || state.signingTransaction
              ? context.loc.txDetailsLoading
              : null,
          onBack: () {
            if (!awaitingSwapFallback) _backWithinSend(context);
          },
          footer: sendReviewAction(
            sending ? context.loc.sendSending : context.loc.sendConfirm,
            fee == null || sending || state.disableConfirmSend ? null : confirm,
          ),
        );
      },
    );
  }
}

/// The prototype's `s-mywallet` picker, shared by Send, Sweep and Multiple
/// recipients. A wallet with an [unavailable] reason is listed, greyed out,
/// with that reason as its subtitle.
Future<SendSource?> _pickOwnWallet(
  BuildContext context,
  List<SendSource> wallets, {
  String? Function(SendSource wallet)? unavailable,
}) {
  return BullBottomSheet.show<SendSource>(
    context: context,
    child: Builder(
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            BullSpacing.page,
            BullSpacing.xs,
            BullSpacing.page,
            BullSpacing.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  context.loc.sendToMyWallet,
                  style: context.bullType.sheetTitle,
                ),
              ),
              const Gap(BullSpacing.sm),
              Flexible(
                child: SingleChildScrollView(
                  child: BullListGroup(
                    children: [
                      for (final wallet in wallets)
                        BullListRow(
                          title: wallet.displayLabel(context),
                          subtitle:
                              unavailable?.call(wallet) ??
                              wallet.typeLabel(context),
                          enabled: unavailable?.call(wallet) == null,
                          icon: BullIcons.accountBalanceWallet,
                          density: BullListRowDensity.tall,
                          value: switch (wallet.balanceSat) {
                            final balance? => FormatAmount.sats(
                              balance.toInt(),
                            ),
                            null => null,
                          },
                          showChevron: false,
                          onTap: () => Navigator.of(sheetContext).pop(wallet),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

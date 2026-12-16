import 'package:swaps/order_swaps.dart';
import 'package:sync/sync.dart' hide Wallet;
import 'package:primitives/primitives.dart' show BitcoinNetwork, LiquidNetwork;
import 'package:address_view/address_view.dart';
import 'package:swap_feature/src/domain/usecases/load_transfer_preferences_usecase.dart';
import 'package:swap_feature/src/domain/usecases/read_transfer_payment_animations_usecase.dart';
import 'package:spend/fee_preview.dart';
import 'package:spend/spend.dart';
import 'package:bloc_concurrency/bloc_concurrency.dart';

import '../domain/transfer_destination.dart';
import '../domain/transfer_source.dart';
import '../domain/swap_amount_conversion.dart';
import '../domain/usecases/get_swap_amount_quotes_usecase.dart';

import 'package:bull_pricer/bull_pricer.dart';
import 'package:swap_feature/src/domain/boltz_lockup_estimate_address.dart';
import 'package:primitives/primitives.dart'
    show
        BitcoinTransactionRecipient,
        BitcoinUnit,
        ConvertAmount,
        Err,
        FormatAmount,
        Ok,
        Result,
        Sats;

import 'dart:async';

import 'package:spend/legacy_exceptions.dart';
import 'package:send/send.dart';
import 'package:fees/fees.dart';
import 'package:swap_feature/src/domain/usecases/load_transfer_network_fees_usecase.dart';
import 'package:swaps/swaps.dart';
import 'package:transactions/transactions.dart'
    show WalletTransaction, $WalletTransactionCopyWith;
import 'package:swap_feature/src/domain/usecases/verify_transfer_lockup_usecase.dart';
import 'package:swap_feature/src/domain/usecases/watch_transfer_settlement_usecase.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:satoshifier/payment_request.dart';
import 'package:swap_feature/src/domain/entities/swap_wallet.dart';
import 'package:swap_feature/src/domain/usecases/load_swap_wallets_usecase.dart';
import 'package:swap_feature/src/domain/usecases/read_swap_coins_usecase.dart';
import 'package:fees_feature/fee_ui.dart';
import 'package:address_view/payment_destination.dart';
import 'package:swap_feature/src/domain/swaps_failure_mapping.dart';
import 'package:swap_feature/src/domain/usecases/get_swap_exchange_rate_usecase.dart';
import 'package:swap_feature/src/domain/usecases/check_swap_spend_admission_usecase.dart';
import 'package:swap_feature/src/domain/usecases/get_swap_route_usecase.dart';
import 'package:swap_feature/src/presentation/transfer_confirm_error.dart';
import 'package:swap_feature/src/presentation/order_payin_retry_policy.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:dio/dio.dart';

part 'transfer_event.dart';
part 'transfer_state.dart';

part 'transfer_bloc.freezed.dart';

class TransferBloc extends Bloc<TransferEvent, TransferState>
    implements FeeModalActionsPort, FeeModalStatePort {
  TransferBloc({
    required this._loadPreferencesUsecase,
    this._getSwapAmountQuotesUsecase,
    required this._getWalletsUsecase,
    required this._loadNetworkFeesUsecase,
    required this._synchronizeWallet,
    required this._verifyChainSwapAmountSendUsecase,
    required this._spend,
    required this._orders,
    required this._checkSwapSpendAdmissionUsecase,
    required this._detectBitcoinStringUsecase,
    required this._getReceiveAddressUsecase,
    required this._getCoinsUsecase,
    required this._getSwapExchangeRateUsecase,
    required this._consolidation,
    required this._getSwapRouteUsecase,
    required this._getSwapLimitsAndFeesUsecase,
    required this._createBitcoinToLiquidSwapUsecase,
    required this._createLiquidToBitcoinSwapUsecase,
    required this._recordSwapLockupUsecase,
    required this._recordPendingSwapLockupUsecase,
    required this._dropPendingSwapLockupUsecase,
    required this._watchSwapUsecase,
    required this._watchSettlement,
    ReadTransferPaymentAnimationsUsecase? readPaymentAnimationsUsecase,
    this._destinations,
    this._sources,
    ValueListenable<bool>? receivingOff,
    ValueListenable<bool>? sendingOff,
  }) : _readPaymentAnimationsUsecase = readPaymentAnimationsUsecase,
       _receivingOff = receivingOff,
       _sendingOff = sendingOff,
       super(
         TransferState(
           sendingOff: sendingOff?.value ?? false,
           receivingOff: receivingOff?.value ?? false,
           showPaymentAnimations: readPaymentAnimationsUsecase == null
               ? true
               : null,
         ),
       ) {
    _receivingOff?.addListener(_onModeChanged);
    _sendingOff?.addListener(_onModeChanged);
    final readAnimations = _readPaymentAnimationsUsecase;
    if (readAnimations != null) {
      unawaited(
        readAnimations.execute().then((enabled) {
          if (!isClosed) add(TransferEvent.paymentAnimationsRead(enabled));
        }),
      );
    }
    on<TransferPaymentAnimationsRead>(
      (event, emit) =>
          emit(state.copyWith(showPaymentAnimations: event.enabled)),
    );
    on<TransferStarted>(_onStarted);
    on<TransferWalletsChanged>(_onWalletsChanged);
    on<TransferAmountChanged>(_onAmountChanged);
    on<TransferAmountEntryChanged>(
      _onAmountEntryChanged,
      transformer: sequential(),
    );
    on<TransferMaxSelected>(_onMaxSelected);
    on<TransferAmountEditingResumed>((event, emit) {
      if (state.txId.isNotEmpty) return;
      _invalidateTransactionContract(
        emit,
        recipientChanged: state.fromWallet?.isSource == true,
      );
      emit(state.copyWith(confirmedConversion: null));
      add(const TransferAmountQuotesRequested());
    });
    on<TransferAmountQuotesRequested>(
      _onAmountQuotesRequested,
      transformer: droppable(),
    );
    on<TransferSwapCreated>(_onSwapCreated);
    on<TransferConfirmed>(_onConfirmed);
    on<TransferSendToExternalToggled>(_onSendToExternalToggled);
    on<TransferExternalAddressChanged>(_onExternalAddressChanged);
    on<TransferReceiveExactAmountToggled>(_onReceiveExactAmountToggled);
    on<TransferReplaceByFeeChanged>(_onReplaceByFeeChanged);
    on<TransferUtxosSelected>(_onUtxosSelected);
    on<TransferLoadUtxos>(_onLoadUtxos);
    on<TransferFeeOptionSelected>(_onFeeOptionSelected);
    on<TransferCustomFeeChanged>(_onCustomFeeChanged);
    on<TransferCustomFeeArmed>(_onCustomFeeArmed);
    on<TransferCustomFeeDisarmed>(_onCustomFeeDisarmed);
    on<TransferCustomFeeFinalized>(_onCustomFeeFinalized);
    on<TransferCustomFeePreviewRequested>(_onCustomFeePreviewRequested);
    on<TransferPresetFeesPreviewRequested>(_onPresetFeesPreviewRequested);
    on<TransferOrderSwapUpdated>(_onOrderSwapUpdated);
    on<TransferBoltzSwapUpdated>(_onBoltzSwapUpdated);
    on<TransferBoltzSwapWatchFailed>(_onBoltzSwapWatchFailed);
    on<TransferReceiveTransactionUpdated>(_onReceiveTransactionUpdated);
    on<TransferModeChanged>(_onModeChangedEvent);
  }

  final GetSwapAmountQuotesUsecase? _getSwapAmountQuotesUsecase;
  Timer? _amountQuoteTimer;
  int? _preparingAmountGeneration;
  SpendFailure? _lastMaxFailure;
  final LoadTransferPreferencesUsecase _loadPreferencesUsecase;
  final LoadSwapWalletsUsecase _getWalletsUsecase;
  final LoadTransferNetworkFeesUsecase _loadNetworkFeesUsecase;
  final Future<Result<void, SyncFailure>> Function(WalletKey)
  _synchronizeWallet;
  final VerifyTransferLockupUsecase _verifyChainSwapAmountSendUsecase;
  final Spend _spend;
  final OrderSwaps _orders;
  RejectedOrderPayin? _rejectedOrderPayin;

  bool get canRetryRejectedOrderPayin =>
      _rejectedOrderPayin?.allows(state.orderSwap) ?? false;
  final _spendPreviews = SpendFeePreview();

  bool _insufficientSpend(SpendFailure failure) =>
      failure is SpendInsufficientFundsFailure ||
      failure is SpendInsufficientFundsForFeesFailure ||
      failure is SpendNoSpendableInputsFailure ||
      failure is SpendSelectedInputsUnavailableFailure;

  SwapFailure _spendFailure(SpendFailure failure) => switch (failure) {
    SpendUnavailableFailure(:final busy) => SwapSpendBlockedFailure(busy: busy),
    SpendBroadcastOutcomeUnknownFailure() ||
    SpendAlreadyInChainFailure() => const SwapLockupPendingFailure(),
    SpendSignedTransactionMismatchFailure() => const SwapOrderMismatchFailure(),
    _ => const SwapUnexpectedFailure(),
  };

  Future<Result<SpendBroadcastReceipt, SpendFailure>> _broadcastPrepared(
    String bytes, {
    required bool liquid,
  }) async => switch ((liquid, state.bitcoinSignature, state.liquidSignature)) {
    (false, final bitcoin?, _) when bitcoin.signedTransaction == bytes =>
      _spend.broadcastBitcoin(bitcoin),
    (true, _, final pset?) when pset.signedPset == bytes =>
      _spend.broadcastLiquid(pset),
    _ => const Err(SpendInvalidRequestFailure()),
  };

  final CheckSwapSpendAdmissionUsecase _checkSwapSpendAdmissionUsecase;
  StreamSubscription<Result<OrderSwapRecord, SwapFailure>>?
  _orderSwapSubscription;
  final DetectBitcoinStringUsecase _detectBitcoinStringUsecase;
  final AddressView _getReceiveAddressUsecase;
  final ReadSwapCoinsUsecase _getCoinsUsecase;
  final GetSwapExchangeRateUsecase _getSwapExchangeRateUsecase;
  final Consolidation _consolidation;
  final GetSwapRouteUsecase _getSwapRouteUsecase;
  final GetSwapLimitsAndFeesUsecase _getSwapLimitsAndFeesUsecase;
  final CreateBitcoinToLiquidSwapUsecase _createBitcoinToLiquidSwapUsecase;
  final CreateLiquidToBitcoinSwapUsecase _createLiquidToBitcoinSwapUsecase;
  final RecordSwapLockupUsecase _recordSwapLockupUsecase;
  final RecordPendingSwapLockupUsecase _recordPendingSwapLockupUsecase;
  final DropPendingSwapLockupUsecase _dropPendingSwapLockupUsecase;
  final WatchSwapUsecase _watchSwapUsecase;
  StreamSubscription<Result<Swap, SwapsFailure>>? _boltzSwapSubscription;
  final WatchTransferSettlementUsecase _watchSettlement;
  final ReadTransferPaymentAnimationsUsecase? _readPaymentAnimationsUsecase;
  final List<TransferDestination> Function()? _destinations;
  final List<TransferSource> Function()? _sources;
  final ValueListenable<bool>? _receivingOff;
  final ValueListenable<bool>? _sendingOff;
  StreamSubscription<WalletTransaction>? _receiveSubscription;
  String? _watchedReceiveTxId;
  int _transactionGeneration = 0;

  /// Bumped by [_clearBitcoinFeePreviews]; a preview build captures it
  /// before its `await` and re-checks before writing back, so an
  /// input-shape change mid-build discards the stale result instead of
  /// repopulating an emptied cache. Mirrors `SendCubit`.
  int _bitcoinPreviewEpoch = 0;

  @override
  Future<void> close() async {
    _receivingOff?.removeListener(_onModeChanged);
    _sendingOff?.removeListener(_onModeChanged);
    _amountQuoteTimer?.cancel();
    await Future.wait([
      _orderSwapSubscription?.cancel() ?? Future.value(),
      _boltzSwapSubscription?.cancel() ?? Future.value(),
      _receiveSubscription?.cancel() ?? Future.value(),
    ]);
    return super.close();
  }

  Future<void> _onStarted(
    TransferStarted event,
    Emitter<TransferState> emit,
  ) async {
    emit(state.copyWith(isStarting: true, autoReview: event.review));
    try {
      final TransferPreferences settings;
      switch (await _loadPreferencesUsecase.execute()) {
        case Ok(:final value):
          settings = value;
        case Err(:final failure):
          emit(state.copyWith(startError: failure));
          return;
      }
      if (_getSwapAmountQuotesUsecase != null) {
        add(const TransferAmountQuotesRequested());
        _amountQuoteTimer ??= Timer.periodic(const Duration(minutes: 1), (_) {
          if (!isClosed) add(const TransferAmountQuotesRequested());
        });
      }
      final (walletsResult, feesResult, exchangeRateResult) = await (
        _getWalletsUsecase.execute(settings.activeNetwork),
        _loadNetworkFeesUsecase.execute(settings.activeNetwork),
        _getSwapExchangeRateUsecase.execute(
          currencyCode: settings.currencyCode,
        ),
      ).wait;
      final TransferNetworkFees fees;
      switch (feesResult) {
        case Ok(:final value):
          fees = value;
        case Err(:final failure):
          emit(state.copyWith(startError: failure));
          return;
      }
      final double? exchangeRate;
      switch (exchangeRateResult) {
        case Ok(:final value):
          exchangeRate = value;
        // A transfer works without a price: no fiat value is shown then.
        case Err(failure: SwapPriceUnavailableFailure()):
          exchangeRate = null;
        case Err(:final failure):
          emit(state.copyWith(startError: failure));
          return;
      }
      final sendingOff = _sendingOff?.value ?? false;
      final receivingOff = _receivingOff?.value ?? false;
      final List<SwapWallet> wallets;
      switch (walletsResult) {
        case Ok(:final value):
          wallets = [
            ...value,
            for (final d in _destinations?.call() ?? const [])
              if (d.network.env == settings.activeNetwork)
                SwapWallet.destination(d, balanceSat: await d.balanceSat()),
            for (final s in _sources?.call() ?? const [])
              if (s.network.env == settings.activeNetwork)
                SwapWallet.source(s, balanceSat: await s.balanceSat()),
          ];
          if (wallets.isEmpty) {
            emit(
              state.copyWith(
                startError: const SwapUnexpectedFailure(
                  'no wallets for the active environment',
                ),
              ),
            );
            return;
          }
        // Reported the same way as every other start failure in this handler,
        // with the failure type only; `finally` still clears isStarting.
        case Err(:final failure):
          emit(
            state.copyWith(
              startError: SwapUnexpectedFailure(
                'wallets: ${failure.runtimeType}',
              ),
            ),
          );
          return;
      }
      var (fromWallet, toWallet) = _defaultPair(
        wallets,
        sendingOff: sendingOff,
        receivingOff: receivingOff,
      );
      final pendingResult = await _orders.getPendingOrders();
      if (pendingResult case Ok(:final value)) {
        final activeNetwork = settings.activeNetwork;
        final pendingTransfer = value
            .where(
              (order) =>
                  order.purpose == OrderSwapPurpose.transfer &&
                  order.network.env == activeNetwork,
            )
            .firstOrNull;
        if (pendingTransfer != null) {
          final pendingFrom = wallets
              .where((wallet) => wallet.id == pendingTransfer.sourceWalletId)
              .firstOrNull;
          final pendingTo = wallets
              .where(
                (wallet) => wallet.id == pendingTransfer.destinationWalletId,
              )
              .firstOrNull;
          if (pendingFrom != null &&
              pendingTo != null &&
              _isAllowedPair(
                pendingFrom,
                pendingTo,
                sendingOff: sendingOff,
                receivingOff: receivingOff,
              )) {
            fromWallet = pendingFrom;
            toWallet = pendingTo;
          }
        }
      }
      final pFrom = wallets
          .where((w) => w.id == event.fromWalletId)
          .firstOrNull;
      final pTo = wallets.where((w) => w.id == event.toWalletId).firstOrNull;
      final presetsApplied =
          pFrom != null &&
          pTo != null &&
          _isAllowedPair(
            pFrom,
            pTo,
            sendingOff: sendingOff,
            receivingOff: receivingOff,
          );
      if (presetsApplied) {
        fromWallet = pFrom;
        toWallet = pTo;
      }
      // Set the bitcoin network fees and liquid network fees already here,
      //  since they are needed for the rest of the initialization steps, like
      //  calculating the max amount.
      emit(
        state.copyWith(
          sendingOff: sendingOff,
          receivingOff: receivingOff,
          bitcoinUnit: settings.bitcoinUnit,
          wallets: wallets,
          fromWallet: fromWallet,
          toWallet: toWallet,
          presetsApplied: presetsApplied,
          selectedFeeOption: event.review && presetsApplied
              ? FeeSelection.fastest
              : state.selectedFeeOption,
          bitcoinNetworkFees: fees.bitcoin,
          liquidNetworkFees: fees.liquid,
          fiatCurrencyCode: settings.currencyCode,
          exchangeRate: exchangeRate,
        ),
      );

      final maxAmountSat = fromWallet != null
          ? await getMaxAmountSat(fromWallet)
          : null;

      emit(state.copyWith(maxAmountSat: maxAmountSat));
      if (presetsApplied && event.max) {
        _onMaxSelected(const TransferMaxSelected(), emit);
      }
      await _loadSwapRoute(emit);
      if (!presetsApplied) await _resumePendingTransfer(emit);
      if (event.review && presetsApplied && event.max) {
        await _reviewMaxPresets(
          emit,
          fromWallet: fromWallet,
          maxAmountSat: maxAmountSat,
        );
      }
    } catch (e) {
      emit(state.copyWith(startError: SwapUnexpectedFailure(e.toString())));
    } finally {
      emit(
        state.copyWith(
          isStarting: false,
          autoReview: state.autoReview && state.isReadyToConfirm,
        ),
      );
    }
  }

  Future<void> _reviewMaxPresets(
    Emitter<TransferState> emit, {
    required SwapWallet? fromWallet,
    required int? maxAmountSat,
  }) async {
    if (maxAmountSat != null && maxAmountSat > 0) {
      await _onSwapCreated(TransferSwapCreated(state.amount), emit);
      return;
    }
    switch (_lastMaxFailure) {
      case final SpendUnavailableFailure failure:
        emit(state.copyWith(swapFailure: _spendFailure(failure)));
      case SpendConsolidationRequiredFailure():
        emit(state.copyWith(consolidationRequired: true));
      case final failure? when !_insufficientSpend(failure):
        emit(
          state.copyWith(
            swapCreationException: SwapCreationException(
              fromWallet?.isLiquid == true
                  ? 'liquid_transaction_build_failed'
                  : 'bitcoin_transaction_build_failed',
            ),
          ),
        );
      default:
        emit(
          state.copyWith(
            swapFailure: fromWallet?.balanceSat == null
                ? const SwapUnexpectedFailure('wallet balance unavailable')
                : null,
            swapCreationException: fromWallet?.balanceSat == null
                ? null
                : InsufficientFundsSwapException(),
          ),
        );
    }
  }

  Future<void> _loadSwapRoute(Emitter<TransferState> emit) async {
    final route = await _getSwapRouteUsecase.execute();
    emit(state.copyWith(swapRoute: route));
    if (!route.startsWithBoltz) return;
    final (btcToLbtc, lbtcToBtc) = await (
      _getSwapLimitsAndFeesUsecase.execute(SwapType.bitcoinToLiquid),
      _getSwapLimitsAndFeesUsecase.execute(SwapType.liquidToBitcoin),
    ).wait;
    emit(
      state.copyWith(
        btcToLbtcSwapLimitsAndFees: switch (btcToLbtc) {
          Ok(:final value) => value,
          Err() => null,
        },
        lbtcToBtcSwapLimitsAndFees: switch (lbtcToBtc) {
          Ok(:final value) => value,
          Err() => null,
        },
      ),
    );
  }

  Future<void> _resumePendingTransfer(Emitter<TransferState> emit) async {
    final fromWallet = state.fromWallet;
    if (fromWallet == null) return;
    final pendingResult = await _orders.getPendingOrders();
    if (pendingResult case Err()) return;
    final pending =
        (pendingResult as Ok<List<OrderSwapRecord>, SwapFailure>).value;
    final record = pending.where((candidate) {
      final expectedInNetwork = fromWallet.isLiquid
          ? OrderSwapNetwork.liquid
          : OrderSwapNetwork.bitcoin;
      final expectedOutNetwork = state.toWallet?.isLiquid == true
          ? OrderSwapNetwork.liquid
          : OrderSwapNetwork.bitcoin;
      final amountMatches =
          state.amount.isEmpty ||
          candidate.requestedAmountSat == BigInt.from(state.inputAmountSat);
      return candidate.purpose == OrderSwapPurpose.transfer &&
          candidate.network == fromWallet.network &&
          candidate.inNetwork == expectedInNetwork &&
          candidate.outNetwork == expectedOutNetwork &&
          amountMatches &&
          candidate.sourceWalletId == fromWallet.id &&
          candidate.destinationWalletId == state.toWallet?.id;
    }).firstOrNull;
    if (record == null || record.order == null) return;

    final order = record.order!;
    final isExpired =
        record.localStatus == OrderSwapLocalStatus.expired ||
        !order.confirmationDeadline.isAfter(DateTime.now());
    final displaySwap = Swap.chain(
      id: record.localId,
      keyIndex: 0,
      type: fromWallet.isLiquid
          ? SwapType.liquidToBitcoin
          : SwapType.bitcoinToLiquid,
      status: isExpired
          ? SwapStatus.expired
          : transferSwapStatusForOrderSwap(record.localStatus),
      network: record.network,
      creationTime: record.createdAt,
      sendWalletId: fromWallet.id,
      paymentAddress: order.payinAddress,
      paymentAmount: order.payinAmountSat.toInt(),
      receiveWalletId: state.toWallet?.id,
      receiveAddress: record.destination,
      refundAddress: record.fallback,
      fees: SwapFees(
        boltzFee: (order.payinAmountSat - order.payoutAmountSat).toInt(),
      ),
    ) as ChainSwap;

    if (isExpired) {
      emit(
        state.copyWith(orderSwap: record, swap: displaySwap, signedPsbt: ''),
      );
      return;
    }
    final resumable =
        record.localStatus == OrderSwapLocalStatus.readyToBroadcast ||
        record.localStatus == OrderSwapLocalStatus.broadcastUnknown;
    if (!resumable || !record.hasPreparedPayin) return;
    emit(
      state.copyWith(
        orderSwap: record,
        swap: displaySwap,
        signedPsbt: record.signedPayinTransaction!,
        amount: state.bitcoinUnit == BitcoinUnit.sats
            ? record.requestedAmountSat.toString()
            : ConvertAmount.satsToBtc(record.requestedAmountSat.toInt())
                  .toString(),
        receiveAddress: record.destination,
      ),
    );
    _watchExchangeOrderSwap(record.localId);
  }

  Future<void> _onWalletsChanged(
    TransferWalletsChanged event,
    Emitter<TransferState> emit,
  ) async {
    SwapWallet newFromWallet = event.fromWallet;
    SwapWallet? newToWallet = event.toWallet;

    if (newFromWallet.isWatchOnly || !_isAllowedSource(newFromWallet)) {
      return;
    }

    final isFromWalletChanged = newFromWallet != state.fromWallet;

    if (newToWallet == null || !_isAllowedPair(newFromWallet, newToWallet)) {
      if (newToWallet != null &&
          newToWallet.isDestination &&
          (!isFromWalletChanged || newToWallet != state.toWallet)) {
        return;
      }
      if (isFromWalletChanged) {
        final replacement = _pickToFor(newFromWallet, state.wallets);
        if (replacement == null &&
            !state.receivingOff &&
            !state.sendToExternal) {
          return;
        }
        newToWallet = replacement;
      } else if (newToWallet case final targetTo?) {
        final replacement = state.wallets
            .where((w) => _isAllowedPair(w, targetTo))
            .firstOrNull;
        if (replacement == null) return;
        newFromWallet = replacement;
      } else {
        return;
      }
    }
    final wasFromWalletChanged = newFromWallet != state.fromWallet;
    final wasToWalletChanged = newToWallet != state.toWallet;
    final hadExternalAddress = state.externalAddress.isNotEmpty;
    final externalAddressToRevalidate = state.externalAddress;
    final sendToExternal = state.sendToExternal;

    final clearSourceMax = newFromWallet.isSource && state.maxSelected;
    emit(
      state.copyWith(
        fromWallet: newFromWallet,
        toWallet: newToWallet,
        // Since the from wallet is changed, there will be a new balance and thus a
        //  new max amount to calculate. Set to null while recalculating.
        maxAmountSat: null,
        maxSelected: newFromWallet.isSource ? false : state.maxSelected,
        amount: clearSourceMax ? '' : state.amount,
      ),
    );
    // SwapWallet swap invalidates every cached preview (different UTXOs +
    // descriptor + script type). Skip when the picker landed on the
    // same fromWallet.
    if (wasFromWalletChanged || wasToWalletChanged) {
      _invalidateTransactionContract(emit, recipientChanged: true);
    }

    final generation = _transactionGeneration;

    // Proactively flag consolidation when the source is a Liquid wallet with
    // too many UTXOs, so the card shows before the swap build is attempted.
    // The ConsolidationRequiredException remains the backstop on the build.
    // Routed through Consolidation (the same check the
    // consolidation banner and `send` use) rather than re-deriving the
    // comparison here from this bloc's own UTXO read, so all three surfaces
    // can never disagree about whether the wallet needs consolidating.
    if (newFromWallet.isLiquid) {
      try {
        final consolidationRequired = (await _consolidation.isRequired(
          newFromWallet.id,
        )).fold((value) => value, (_) => false);
        if (generation != _transactionGeneration) return;
        emit(state.copyWith(consolidationRequired: consolidationRequired));
      } catch (_) {
        // Best-effort: leave the flag as-is on a read failure.
      }
    } else if (state.consolidationRequired) {
      emit(state.copyWith(consolidationRequired: false));
    }

    final maxAmountSat = await getMaxAmountSat(newFromWallet);
    if (generation != _transactionGeneration) return;
    emit(
      state.copyWith(
        maxAmountSat: maxAmountSat,
        amount: state.maxSelected
            ? maxAmountSat == null
                  ? ''
                  : Sats.fromInt(maxAmountSat).toBitcoinText(state.bitcoinUnit)
            : state.amount,
      ),
    );

    if (wasFromWalletChanged && sendToExternal && hadExternalAddress) {
      add(TransferEvent.externalAddressChanged(externalAddressToRevalidate));
    }
  }

  bool get _amountIsFrozen =>
      _preparingAmountGeneration == _transactionGeneration ||
      state.continueClicked ||
      state.isCreatingSwap ||
      state.signedPsbt.isNotEmpty ||
      state.swap != null ||
      state.orderSwap != null;

  Future<void> _onAmountQuotesRequested(
    TransferAmountQuotesRequested event,
    Emitter<TransferState> emit,
  ) async {
    final quotes = _getSwapAmountQuotesUsecase;
    if (quotes == null || _amountIsFrozen) {
      return;
    }
    final result = await quotes.execute();
    if (emit.isDone || _amountIsFrozen) return;
    switch (result) {
      case Ok(:final value):
        emit(state.copyWith(amountQuotes: value));
      case Err():
        emit(state.copyWith(amountQuotes: const {}));
    }
  }

  Future<void> _onAmountEntryChanged(
    TransferAmountEntryChanged event,
    Emitter<TransferState> emit,
  ) async {
    if (_amountIsFrozen) return;
    final amountFailure = SwapAmountConversion.validateQuantity(event.sats);
    if (amountFailure != null) {
      emit(
        state.copyWith(
          amountEntryValid: false,
          amountConversion: null,
          swapFailure: amountFailure,
        ),
      );
      return;
    }
    if (event.isEdit) {
      final sats = event.sats;
      await _onAmountChanged(
        TransferAmountChanged(
          sats == null ? '' : Sats(sats).toBitcoinText(state.bitcoinUnit),
        ),
        emit,
      );
    }
    final conversion = event.isEdit
        ? SwapAmountConversion.fromEdit(
            sats: event.sats,
            currencyCode: event.currencyCode,
            text: event.text,
            rate: event.rate,
            quotedAt: event.quotedAt,
          )
        : state.amountConversion;
    emit(
      state.copyWith(
        amountEntryValid: event.isValid,
        amountConversion: conversion,
      ),
    );
  }

  void _onMaxSelected(TransferMaxSelected event, Emitter<TransferState> emit) {
    if (state.fromWallet?.isSource == true) return;
    final max = state.maxAmountSat;
    if (max == null || max <= 0) return;
    _invalidateTransactionContract(emit);
    emit(
      state.copyWith(
        amount: Sats.fromInt(max).toBitcoinText(state.bitcoinUnit),
        maxSelected: true,
        receiveExactAmount: false,
        amountConversion: null,
        amountEntryValid: true,
        swapFailure: null,
        swapCreationException: null,
      ),
    );
  }

  Future<void> _onAmountChanged(
    TransferAmountChanged event,
    Emitter<TransferState> emit,
  ) async {
    if (state.amount == event.amount && !state.maxSelected) return;
    var updated = state.copyWith(
      amount: event.amount,
      maxSelected: false,
      amountConversion: null,
      swapCreationException: null,
      swapFailure: null,
    );
    // Sending the max drains the wallet, so an exact receivable amount can
    // not be honored — force the toggle off while max is selected. Editing
    // the amount away from max re-enables the toggle (off, user re-opts-in).
    if (updated.isMaxSelected && updated.receiveExactAmount) {
      updated = updated.copyWith(receiveExactAmount: false);
    }
    emit(updated);
    // Amount is part of the cache fingerprint (see _clearBitcoinFeePreviews).
    _invalidateTransactionContract(emit);
  }

  Future<void> _onSwapCreated(
    TransferSwapCreated event,
    Emitter<TransferState> emit,
  ) async {
    if (!state.amountEntryValid ||
        _preparingAmountGeneration == _transactionGeneration) {
      return;
    }
    final max = state.maxAmountSat;
    if (state.maxSelected &&
        (state.fromWallet?.isSource == true || max == null || max <= 0)) {
      return;
    }
    final parsed = Sats.tryParseBitcoin(event.amount, state.bitcoinUnit);
    if (parsed == null || parsed.value == BigInt.zero) return;
    final inputAmountSat = parsed.value.toInt();
    final isMaxSend = state.isMaxSelected && state.fromWallet?.isSource != true;
    final conversion = state.amountConversion;
    final generation = ++_transactionGeneration;
    _preparingAmountGeneration = generation;
    try {
      emit(state.copyWith(continueClicked: true, isCreatingSwap: true));
      await _stopWatchingSwaps();
      if (generation != _transactionGeneration || emit.isDone) return;
      emit(
        state.copyWith(
          swap: null,
          orderSwap: null,
          signedPsbt: '',
          receiveAddress: null,
          bitcoinAbsoluteFeesSat: null,
          liquidAbsoluteFeesSat: null,
          isCreatingSwap: true,
          confirmedConversion: conversion,
          continueClicked: true,
          swapCreationException: null,
          swapFailure: null,
        ),
      );
      try {
        // Insufficient balance is surfaced as an inline form error on the
        // amount field (see SwapAmountInput); stop here so no swap is created.
        final fromWallet = state.fromWallet;
        final balanceSat = fromWallet?.balanceSat?.toInt();
        if (fromWallet == null ||
            balanceSat == null ||
            inputAmountSat > balanceSat) {
          return;
        }

        if (!state.isSameChainTransfer) {
          final isExternal = fromWallet.isSource;
          final route = isExternal
              ? null
              : await _getSwapRouteUsecase.execute();
          if (generation != _transactionGeneration) return;
          if (route != null) emit(state.copyWith(swapRoute: route));
          if (route == null || route.startsWithBoltz) {
            if (!isExternal &&
                !await _spendPreconditionsReadable(emit, generation)) {
              return;
            }
            final boltzFailure = await _createBoltzChainTransfer(
              emit,
              inputAmountSat: inputAmountSat,
              isMaxSend: isMaxSend,
              generation: generation,
            );
            if (boltzFailure == null) return;
            if (route == null ||
                !route.fallsBackToExchangeAfter(boltzFailure)) {
              if (generation == _transactionGeneration) {
                emit(
                  state.copyWith(
                    swapFailure: boltzFailure.toSwapFailure(
                      amountSat: inputAmountSat,
                    ),
                  ),
                );
              }
              return;
            }
            log.fine(
              '[Transfer] Boltz unavailable, falling back to the exchange '
              '(${boltzFailure.runtimeType})',
            );
          }
          await _createExchangeChainTransfer(
            emit,
            inputAmountSat: inputAmountSat,
            isMaxSend: isMaxSend,
            generation: generation,
          );
          return;
        }

        final bitcoinWalletId = fromWallet.id;
        final toWallet = state.toWallet;
        if (toWallet == null) {
          emit(
            state.copyWith(
              swapCreationException: SwapCreationException(
                'receive_address_unavailable',
              ),
            ),
          );
          return;
        }
        final address = await _toReceiveAddress(toWallet);
        if (generation != _transactionGeneration) return;
        final String receiveAddress;
        switch (address) {
          case final String value:
            receiveAddress = value;
          case null:
            emit(
              state.copyWith(
                swapCreationException: SwapCreationException(
                  'receive_address_lookup_failed',
                ),
              ),
            );
            return;
        }
        if (receiveAddress.isEmpty) {
          emit(
            state.copyWith(
              swapCreationException: SwapCreationException(
                'receive_address_unavailable',
              ),
            ),
          );
          return;
        }
        if (fromWallet.isSource) {
          emit(state.copyWith(receiveAddress: receiveAddress));
          return;
        }

        final selectedFee =
            state.selectedFee ?? state.bitcoinNetworkFees?.fastest;
        if (selectedFee == null) {
          emit(
            state.copyWith(
              swapFailure: const SwapInvalidStateFailure(
                'Network fees are unavailable',
              ),
            ),
          );
          return;
        }
        final preparation = await _spend.prepareBitcoin(
          walletId: bitcoinWalletId,
          recipients: [
            if (isMaxSend)
              BitcoinTransactionRecipient.remainder(address: receiveAddress)
            else
              BitcoinTransactionRecipient.fixed(
                address: receiveAddress,
                amountSat: Sats.fromInt(inputAmountSat),
              ),
          ],
          networkFee: selectedFee,

          selectedInputs: state.selectedUtxos
              .map((coin) => coin.outpoint)
              .toSet(),
          replaceByFee: state.replaceByFee,
        );
        if (generation != _transactionGeneration) return;
        final PreparedBitcoinSpend unsignedPsbtAndTxSize;
        switch (preparation) {
          case Ok(:final value):
            unsignedPsbtAndTxSize = value;
          case Err(failure: final SpendUnavailableFailure failure):
            emit(state.copyWith(swapFailure: _spendFailure(failure)));
            return;
          case Err(:final failure):
            emit(
              state.copyWith(
                swapCreationException: _insufficientSpend(failure)
                    ? InsufficientFundsSwapException()
                    : SwapCreationException('bitcoin_transaction_build_failed'),
              ),
            );
            return;
        }

        final signedPsbtAndTxSizeResult = await _spend.signBitcoin(
          prepared: unsignedPsbtAndTxSize,
        );
        if (generation != _transactionGeneration) return;
        final SignedBitcoinSpend signedPsbtAndTxSize;
        switch (signedPsbtAndTxSizeResult) {
          case Ok(:final value):
            signedPsbtAndTxSize = value;
          case Err(:final failure):
            emit(state.copyWith(swapFailure: _spendFailure(failure)));
            return;
        }

        final signedPsbt = signedPsbtAndTxSize.signedTransaction;
        final bitcoinAbsoluteFeesSat = unsignedPsbtAndTxSize.fee.value.toInt();
        if (generation != _transactionGeneration) return;

        emit(
          state.copyWith(
            signedPsbt: signedPsbt,
            bitcoinSignature: signedPsbtAndTxSize,
            bitcoinAbsoluteFeesSat: bitcoinAbsoluteFeesSat,
            bitcoinTxSize: signedPsbtAndTxSize.txSize,
            receiveAddress: receiveAddress,
            amount: _builtAmountText(
              unsignedPsbtAndTxSize,
              isMaxSend: isMaxSend,
              unit: state.bitcoinUnit,
              fallback: event.amount,
            ),
          ),
        );
      } on ConsolidationRequiredException {
        if (generation != _transactionGeneration) return;
        emit(state.copyWith(consolidationRequired: true));
      } catch (e) {
        if (generation != _transactionGeneration) return;
        log.severe(
          message: '[Transfer] swap creation failed (${e.runtimeType})',
          error: e.runtimeType,
          trace: StackTrace.current,
        );
        final swapCreationException = _isInsufficientFundsException(e)
            ? InsufficientFundsSwapException()
            : SwapCreationException(e.toString());
        emit(state.copyWith(swapCreationException: swapCreationException));
      } finally {
        if (generation == _transactionGeneration) {
          emit(state.copyWith(isCreatingSwap: false, continueClicked: false));
        }
      }
    } finally {
      if (_preparingAmountGeneration == generation) {
        _preparingAmountGeneration = null;
      }
    }
  }

  /// Creates a Boltz chain swap and signs the lockup that funds it. Returns
  /// the failure when the caller can decide on the exchange fallback; Boltz
  /// may still have served that creation POST, but no lockup is signed here.
  /// Once the swap exists every later failure throws, never falls back.
  /// Bitcoin funding reads the Payjoin reservations; when they cannot be read
  /// (the runtime still serves the network the app launched on) funding would
  /// fail after the swap was created. Emits the relaunch failure and returns
  /// false in that case.
  Future<bool> _spendPreconditionsReadable(
    Emitter<TransferState> emit,
    int generation,
  ) async {
    final fromWallet = state.fromWallet;
    if (fromWallet == null || fromWallet.isLiquid || fromWallet.isSource) {
      return true;
    }
    final result = await _spend.validateBitcoinSelection(
      walletId: fromWallet.id,
    );
    if (result is Ok<void, SpendFailure>) return true;
    {
      if (generation == _transactionGeneration) {
        emit(state.copyWith(swapFailure: const SwapRelaunchRequiredFailure()));
      }
      return false;
    }
  }

  Future<SwapsFailure?> _createBoltzChainTransfer(
    Emitter<TransferState> emit, {
    required int inputAmountSat,
    required bool isMaxSend,
    required int generation,
  }) async {
    final fromWallet = state.fromWallet;
    if (fromWallet == null) {
      throw SwapCreationException('source_wallet_required');
    }
    if (fromWallet.isHardwareWallet) {
      throw SwapCreationException('hardware_wallet_swap_unavailable');
    }
    if (fromWallet.isLiquid && state.consolidationRequired) {
      throw ConsolidationRequiredException('liquid_consolidation_required');
    }
    final destinationWallet = state.sendToExternal ? null : state.toWallet;
    if (!state.sendToExternal && destinationWallet == null) {
      throw SwapCreationException('destination_wallet_required');
    }
    final externalRecipient = state.sendToExternal
        ? state.externalAddress
        : null;
    if (externalRecipient != null && externalRecipient.isEmpty) {
      throw SwapCreationException('destination_address_required');
    }
    if (externalRecipient != null &&
        (state.externalAddressError != null ||
            !await _receivesOnDestinationChain(
              fromWallet,
              externalRecipient,
            ))) {
      throw SwapCreationException('destination_address_invalid');
    }
    if (generation != _transactionGeneration) return null;
    final swapType = fromWallet.isLiquid
        ? SwapType.liquidToBitcoin
        : SwapType.bitcoinToLiquid;

    var paymentAmountSat = inputAmountSat;
    if (isMaxSend) {
      final networkFee =
          state.selectedFee ??
          (fromWallet.isLiquid
              ? state.liquidNetworkFees?.fastest
              : state.bitcoinNetworkFees?.fastest);
      if (networkFee == null) {
        throw BuildTransactionException('network_fees_unavailable');
      }
      final maxAmountSat = await _boltzMaxAmountSat(
        fromWallet,
        networkFee: networkFee,
      );
      if (generation != _transactionGeneration) return null;
      if (maxAmountSat == null) throw InsufficientFundsSwapException();
      paymentAmountSat = maxAmountSat;
    } else if (state.receiveExactAmount) {
      final limitsAndFees = await _getSwapLimitsAndFeesUsecase.execute(
        swapType,
      );
      if (generation != _transactionGeneration) return null;
      switch (limitsAndFees) {
        case Err(:final failure):
          return failure;
        case Ok(value: (_, final fees)):
          paymentAmountSat = fees.calculateSwapAmountFromReceivableAmount(
            inputAmountSat,
          );
      }
      final knownBalance = fromWallet.balanceSat;
      if (knownBalance == null) throw InsufficientFundsSwapException();
      final availableAmountSat = state.selectedUtxos.isEmpty
          ? knownBalance.toInt()
          : state.selectedUtxoTotalSat;
      if (paymentAmountSat > availableAmountSat) {
        throw InsufficientFundsSwapException();
      }
    }

    final ChainSwapDestination destination;
    if (externalRecipient != null) {
      destination = ToAddress(externalRecipient);
    } else if (destinationWallet != null) {
      if (destinationWallet.isDestination) {
        throw SwapCreationException('destination_wallet_unsupported');
      }
      destination = ToWallet(destinationWallet.id);
    } else {
      throw SwapCreationException('destination_wallet_required');
    }
    ChainSwapPayer? payer;
    if (fromWallet.source case final source?) {
      final payable = await source.canPay(
        amountSat: BigInt.from(paymentAmountSat),
      );
      if (generation != _transactionGeneration) return null;
      if (!payable) throw InsufficientFundsSwapException();
      final refund = await source.refundAddress();
      if (generation != _transactionGeneration) return null;
      if (refund == null || refund.trim().isEmpty) {
        throw SwapCreationException('receive_address_unavailable');
      }
      payer = FromExternal(fromWallet.id, refundAddress: refund);
    }
    final created = fromWallet.isLiquid
        ? await _createLiquidToBitcoinSwapUsecase.execute(
            sendWalletId: fromWallet.id,
            amountSat: paymentAmountSat,
            destination: destination,
          )
        : payer != null
        ? await _createBitcoinToLiquidSwapUsecase.execute(
            sendWalletId: fromWallet.id,
            amountSat: paymentAmountSat,
            destination: destination,
            payer: payer,
          )
        : await _createBitcoinToLiquidSwapUsecase.execute(
            sendWalletId: fromWallet.id,
            amountSat: paymentAmountSat,
            destination: destination,
          );
    if (generation != _transactionGeneration) return null;

    final ChainSwap swap;
    switch (created) {
      case Err(:final failure):
        return failure;
      case Ok(:final value):
        swap = value;
    }
    _watchBoltzSwap(swap.id);
    if (fromWallet.isSource) {
      emit(
        state.copyWith(
          swap: swap,
          orderSwap: null,
          signedPsbt: '',
          receiveAddress: swap.receiveAddress ?? externalRecipient ?? '',
        ),
      );
      return null;
    }

    final String signedLockup;
    SignedBitcoinSpend? bitcoinSignature;
    SignedLiquidSpend? liquidSignature;
    int? bitcoinAbsoluteFeesSat;
    int? liquidAbsoluteFeesSat;
    int? bitcoinTxSize;
    if (fromWallet.isLiquid) {
      final selectedFee = state.selectedFee ?? state.liquidNetworkFees?.fastest;
      if (selectedFee is! RelativeFee) {
        throw BuildTransactionException('network_fees_unavailable');
      }
      final preparation = await _spend.prepareLiquid(
        walletId: fromWallet.id,
        address: swap.paymentAddress,
        amountSat: isMaxSend ? null : swap.paymentAmount,
        feeRate: selectedFee,
        drain: isMaxSend,
      );
      if (generation != _transactionGeneration) return null;
      final PreparedLiquidSpend unsignedPset;
      switch (preparation) {
        case Ok(:final value):
          unsignedPset = value;
        case Err(:final failure):
          emit(
            state.copyWith(
              consolidationRequired:
                  failure is SpendConsolidationRequiredFailure,
              swapFailure: _spendFailure(failure),
              swapCreationException: _insufficientSpend(failure)
                  ? InsufficientFundsSwapException()
                  : null,
            ),
          );
          return null;
      }
      if (await _verifyChainSwapAmountSendUsecase.execute(
            psbtOrPset: unsignedPset.unsignedPset,
            swap: swap,
            wallet: fromWallet.key,
          )
          case Err()) {
        if (generation != _transactionGeneration) return null;
        emit(
          state.copyWith(
            swapCreationException: SwapCreationException(
              'swap_lockup_mismatch',
            ),
          ),
        );
        return null;
      }
      if (generation != _transactionGeneration) return null;
      final signedResult = await _spend.signLiquid(prepared: unsignedPset);
      if (generation != _transactionGeneration) return null;
      switch (signedResult) {
        case Ok(:final value):
          liquidSignature = value;
          signedLockup = value.signedPset;
        case Err(:final failure):
          emit(state.copyWith(swapFailure: _spendFailure(failure)));
          return null;
      }
      liquidAbsoluteFeesSat = unsignedPset.fee.value.toInt();
      if (generation != _transactionGeneration) return null;
    } else {
      final selectedFee =
          state.selectedFee ?? state.bitcoinNetworkFees?.fastest;
      if (selectedFee == null) {
        throw BuildTransactionException('network_fees_unavailable');
      }
      final preparation = await _spend.prepareBitcoin(
        walletId: fromWallet.id,
        recipients: [
          if (isMaxSend)
            BitcoinTransactionRecipient.remainder(address: swap.paymentAddress)
          else
            BitcoinTransactionRecipient.fixed(
              address: swap.paymentAddress,
              amountSat: Sats.fromInt(swap.paymentAmount),
            ),
        ],
        networkFee: selectedFee,
        selectedInputs: state.selectedUtxos
            .map((coin) => coin.outpoint)
            .toSet(),
        replaceByFee: state.replaceByFee,
      );
      if (generation != _transactionGeneration) return null;
      final PreparedBitcoinSpend unsigned;
      switch (preparation) {
        case Ok(:final value):
          unsigned = value;
        case Err(:final failure):
          emit(
            state.copyWith(
              swapFailure: _spendFailure(failure),
              swapCreationException: _insufficientSpend(failure)
                  ? InsufficientFundsSwapException()
                  : null,
            ),
          );
          return null;
      }
      if (await _verifyChainSwapAmountSendUsecase.execute(
            psbtOrPset: unsigned.unsignedPsbt,
            swap: swap,
            wallet: fromWallet.key,
          )
          case Err()) {
        if (generation != _transactionGeneration) return null;
        emit(
          state.copyWith(
            swapCreationException: SwapCreationException(
              'swap_lockup_mismatch',
            ),
          ),
        );
        return null;
      }
      if (generation != _transactionGeneration) return null;
      final signedResult = await _spend.signBitcoin(prepared: unsigned);
      if (generation != _transactionGeneration) return null;
      final SignedBitcoinSpend signed;
      switch (signedResult) {
        case Ok(:final value):
          signed = value;
          bitcoinSignature = value;
        case Err(:final failure):
          emit(state.copyWith(swapFailure: _spendFailure(failure)));
          return null;
      }
      signedLockup = signed.signedTransaction;
      bitcoinTxSize = signed.txSize;
      bitcoinAbsoluteFeesSat = unsigned.fee.value.toInt();
      if (generation != _transactionGeneration) return null;
      if (!_builtFeeClearsRelay(
        stateToUse: state,
        builtFeeSat: bitcoinAbsoluteFeesSat,
        txSize: bitcoinTxSize,
      )) {
        throw BuildTransactionException('built_fee_below_relay_floor');
      }
    }

    emit(
      state.copyWith(
        swap: swap.copyWith(
          fees: swap.fees?.copyWith(
            lockupFee: bitcoinAbsoluteFeesSat ?? liquidAbsoluteFeesSat,
          ),
        ),
        orderSwap: null,
        signedPsbt: signedLockup,
        bitcoinSignature: bitcoinSignature,
        liquidSignature: liquidSignature,
        bitcoinAbsoluteFeesSat: bitcoinAbsoluteFeesSat,
        liquidAbsoluteFeesSat: liquidAbsoluteFeesSat,
        bitcoinTxSize: bitcoinTxSize,
        receiveAddress: swap.receiveAddress ?? externalRecipient ?? '',
      ),
    );
    return null;
  }

  Future<void> _createExchangeChainTransfer(
    Emitter<TransferState> emit, {
    required int inputAmountSat,
    required bool isMaxSend,
    required int generation,
  }) async {
    final fromWallet = state.fromWallet;
    if (fromWallet == null) {
      throw SwapCreationException('source_wallet_required');
    }
    if (fromWallet.isHardwareWallet) {
      throw SwapCreationException('hardware_wallet_swap_unavailable');
    }

    final destinationWallet = state.sendToExternal ? null : state.toWallet;
    if (!state.sendToExternal && destinationWallet == null) {
      throw SwapCreationException('destination_wallet_required');
    }
    final inNetwork = fromWallet.isLiquid
        ? OrderSwapNetwork.liquid
        : OrderSwapNetwork.bitcoin;
    final outNetwork = fromWallet.isLiquid
        ? OrderSwapNetwork.bitcoin
        : OrderSwapNetwork.liquid;
    final String destinationAddress;
    if (destinationWallet != null) {
      final address = await _toReceiveAddress(destinationWallet);
      if (generation != _transactionGeneration) return;
      switch (address) {
        case final String value:
          destinationAddress = value;
        case null:
          emit(state.copyWith(swapFailure: const SwapUnexpectedFailure()));
          return;
      }
    } else {
      destinationAddress = state.externalAddress;
    }
    if (destinationAddress.isEmpty) {
      throw SwapCreationException('destination_address_required');
    }
    final fallback = await _getReceiveAddressUsecase.receiveAddress(
      walletId: fromWallet.id,
    );
    if (generation != _transactionGeneration) return;
    final String fallbackAddress;
    switch (fallback) {
      case Ok(:final value):
        fallbackAddress = value.address;
      case Err():
        emit(state.copyWith(swapFailure: const SwapUnexpectedFailure()));
        return;
    }
    final isInAmountFixed = isMaxSend || !state.receiveExactAmount;

    final quoteResult = await _orders.getQuote(
      network: fromWallet.network,
      amountSat: BigInt.from(inputAmountSat),
      isInAmountFixed: isInAmountFixed,
      inNetwork: inNetwork,
      outNetwork: outNetwork,
    );
    if (generation != _transactionGeneration) return;
    if (quoteResult case Err(:final failure)) {
      log.warning('[Transfer] quote failed (${failure.runtimeType})');
      emit(state.copyWith(swapFailure: failure));
      return;
    }
    final quote = (quoteResult as Ok<OrderSwapQuote, SwapFailure>).value;
    final availableAmountSat = state.selectedUtxos.isEmpty
        ? fromWallet.balanceSat
        : BigInt.from(state.selectedUtxoTotalSat);
    if (availableAmountSat == null) {
      emit(state.copyWith(swapFailure: const SwapUnexpectedFailure()));
      return;
    }
    if (quote.inAmountSat > availableAmountSat) {
      throw InsufficientFundsSwapException();
    }

    if (!fromWallet.isLiquid) {
      final admission = await _checkSwapSpendAdmissionUsecase.execute(
        fromWallet.key,
      );
      if (generation != _transactionGeneration) return;
      if (admission case Err(:final failure)) {
        emit(state.copyWith(swapFailure: failure));
        return;
      }
    }

    final createResult = await _orders.createOrder(
      amountSat: BigInt.from(inputAmountSat),
      isInAmountFixed: isInAmountFixed,
      inNetwork: inNetwork,
      outNetwork: outNetwork,
      destinationAddress: destinationAddress,
      fallbackAddress: fallbackAddress,
      purpose: OrderSwapPurpose.transfer,
      network: fromWallet.network,
      sourceWalletId: fromWallet.id,
      destinationWalletId: destinationWallet?.id,
      quotedCounterpartAmountSat: isInAmountFixed
          ? quote.outAmountSat
          : quote.inAmountSat,
    );
    if (generation != _transactionGeneration) return;
    if (createResult case Err(:final failure)) {
      log.warning('[Transfer] create failed (${failure.runtimeType})');
      emit(state.copyWith(swapFailure: failure));
      return;
    }
    final created = (createResult as Ok<OrderSwapRecord, SwapFailure>).value;
    final order = created.order!;
    final exchangeFeeSat = order.payinAmountSat - order.payoutAmountSat;
    // A created order and its display projection keep the wallet's exact
    // chain-qualified network.
    final displaySwap = Swap.chain(
      id: created.localId,
      keyIndex: 0,
      type: fromWallet.isLiquid
          ? SwapType.liquidToBitcoin
          : SwapType.bitcoinToLiquid,
      status: SwapStatus.pending,
      network: fromWallet.network,
      creationTime: created.createdAt,
      sendWalletId: fromWallet.id,
      paymentAddress: order.payinAddress,
      paymentAmount: order.payinAmountSat.toInt(),
      receiveWalletId: destinationWallet?.id,
      receiveAddress: destinationAddress,
      refundAddress: fallbackAddress,
      fees: SwapFees(
        boltzFee: exchangeFeeSat > BigInt.zero ? exchangeFeeSat.toInt() : 0,
      ),
    ) as ChainSwap;

    final String signedPayin;
    SignedBitcoinSpend? bitcoinSignature;
    SignedLiquidSpend? liquidSignature;
    final bool isPsbt;
    int? bitcoinAbsoluteFeesSat;
    int? liquidAbsoluteFeesSat;
    int? bitcoinTxSize;
    if (fromWallet.isLiquid) {
      final selectedFee = state.selectedFee ?? state.liquidNetworkFees!.fastest;
      final preparation = await _spend.prepareLiquid(
        walletId: fromWallet.id,
        address: order.payinAddress,
        amountSat: isMaxSend ? null : order.payinAmountSat.toInt(),
        feeRate: selectedFee as RelativeFee,
        drain: isMaxSend,
      );
      if (generation != _transactionGeneration) return;
      final PreparedLiquidSpend unsignedPset;
      switch (preparation) {
        case Ok(:final value):
          unsignedPset = value;
        case Err(:final failure):
          emit(
            state.copyWith(
              signedPsbt: '',
              consolidationRequired:
                  failure is SpendConsolidationRequiredFailure,
              swapCreationException:
                  failure is SpendInsufficientFundsFailure ||
                      failure is SpendInsufficientFundsForFeesFailure
                  ? InsufficientFundsSwapException()
                  : SwapCreationException('liquid_transaction_build_failed'),
            ),
          );
          return;
      }
      if (await _verifyChainSwapAmountSendUsecase.execute(
            psbtOrPset: unsignedPset.unsignedPset,
            swap: displaySwap,
            wallet: fromWallet.key,
          )
          case Err()) {
        if (generation != _transactionGeneration) return;
        emit(
          state.copyWith(
            swapCreationException: SwapCreationException(
              'swap_lockup_mismatch',
            ),
          ),
        );
        return;
      }
      if (generation != _transactionGeneration) return;
      final signedResult = await _spend.signLiquid(prepared: unsignedPset);
      if (generation != _transactionGeneration) return;
      switch (signedResult) {
        case Ok(:final value):
          liquidSignature = value;
          signedPayin = value.signedPset;
        case Err(:final failure):
          emit(state.copyWith(swapFailure: _spendFailure(failure)));
          return;
      }
      liquidAbsoluteFeesSat = unsignedPset.fee.value.toInt();
      if (generation != _transactionGeneration) return;
      isPsbt = false;
    } else {
      final selectedFee =
          state.selectedFee ?? state.bitcoinNetworkFees!.fastest;
      final preparation = await _spend.prepareBitcoin(
        walletId: fromWallet.id,
        recipients: [
          if (isMaxSend)
            BitcoinTransactionRecipient.remainder(address: order.payinAddress)
          else
            BitcoinTransactionRecipient.fixed(
              address: order.payinAddress,
              amountSat: Sats.fromInt(order.payinAmountSat.toInt()),
            ),
        ],
        networkFee: selectedFee,

        selectedInputs: state.selectedUtxos
            .map((coin) => coin.outpoint)
            .toSet(),
        replaceByFee: state.replaceByFee,
      );
      if (generation != _transactionGeneration) return;
      final PreparedBitcoinSpend unsigned;
      switch (preparation) {
        case Ok(:final value):
          unsigned = value;
        case Err(:final failure):
          emit(
            state.copyWith(
              swapCreationException: _insufficientSpend(failure)
                  ? InsufficientFundsSwapException()
                  : SwapCreationException('bitcoin_transaction_build_failed'),
            ),
          );
          return;
      }
      if (await _verifyChainSwapAmountSendUsecase.execute(
            psbtOrPset: unsigned.unsignedPsbt,
            swap: displaySwap,
            wallet: fromWallet.key,
          )
          case Err()) {
        if (generation != _transactionGeneration) return;
        emit(
          state.copyWith(
            swapCreationException: SwapCreationException(
              'swap_lockup_mismatch',
            ),
          ),
        );
        return;
      }
      if (generation != _transactionGeneration) return;
      final signedResult = await _spend.signBitcoin(prepared: unsigned);
      if (generation != _transactionGeneration) return;
      final SignedBitcoinSpend signed;
      switch (signedResult) {
        case Ok(:final value):
          signed = value;
          bitcoinSignature = value;
        case Err(:final failure):
          emit(state.copyWith(swapFailure: _spendFailure(failure)));
          return;
      }
      signedPayin = signed.signedTransaction;
      bitcoinTxSize = signed.txSize;
      bitcoinAbsoluteFeesSat = unsigned.fee.value.toInt();
      if (generation != _transactionGeneration) return;
      if (!_builtFeeClearsRelay(
        stateToUse: state,
        builtFeeSat: bitcoinAbsoluteFeesSat,
        txSize: bitcoinTxSize,
      )) {
        throw BuildTransactionException('built_fee_below_relay_floor');
      }
      isPsbt = true;
    }

    final prepareResult = await _orders.savePreparedPayin(
      localId: created.localId,
      signedTransaction: signedPayin,
      isPsbt: isPsbt,
    );
    if (generation != _transactionGeneration) return;
    if (prepareResult case Err(:final failure)) {
      log.warning(
        '[Transfer] payin persistence failed (${failure.runtimeType})',
      );
      emit(state.copyWith(swapFailure: failure));
      return;
    }
    final prepared = (prepareResult as Ok<OrderSwapRecord, SwapFailure>).value;
    emit(
      state.copyWith(
        swap: displaySwap.copyWith(
          fees: displaySwap.fees?.copyWith(
            lockupFee: bitcoinAbsoluteFeesSat ?? liquidAbsoluteFeesSat,
          ),
        ),
        orderSwap: prepared,
        signedPsbt: signedPayin,
        bitcoinSignature: bitcoinSignature,
        liquidSignature: liquidSignature,
        bitcoinAbsoluteFeesSat: bitcoinAbsoluteFeesSat,
        liquidAbsoluteFeesSat: liquidAbsoluteFeesSat,
        bitcoinTxSize: bitcoinTxSize,
        receiveAddress: destinationAddress,
      ),
    );
    _watchExchangeOrderSwap(prepared.localId);
  }

  Future<void> _onSendToExternalToggled(
    TransferSendToExternalToggled event,
    Emitter<TransferState> emit,
  ) async {
    final receiveExactAmountChanged = state.receiveExactAmount != event.enabled;
    if (state.sendToExternal == event.enabled && !receiveExactAmountChanged) {
      return;
    }
    emit(
      state.copyWith(
        sendToExternal: event.enabled,
        externalAddress: event.enabled ? state.externalAddress : '',
        externalAddressError: event.enabled ? null : null,
        receiveExactAmount: event.enabled,
      ),
    );
    _invalidateTransactionContract(emit, recipientChanged: true);
  }

  Future<void> _onExternalAddressChanged(
    TransferExternalAddressChanged event,
    Emitter<TransferState> emit,
  ) async {
    if (state.externalAddress == event.address) return;
    // Recipient is part of the cache fingerprint — drop every cached
    // preview when the new value differs from what we had cached against.
    _invalidateTransactionContract(emit, recipientChanged: true);
    final generation = _transactionGeneration;
    if (event.address.isEmpty) {
      emit(state.copyWith(externalAddress: '', externalAddressError: null));
      return;
    }

    try {
      final sanitizedText = event.address.trim().replaceAll(
        RegExp(r'^["\"]+|["\"]+$'),
        '',
      );

      final fromWallet = state.fromWallet;
      if (fromWallet == null) {
        emit(
          state.copyWith(
            externalAddress: sanitizedText,
            externalAddressError: const SwapSourceWalletMissingFailure(),
          ),
        );
        return;
      }

      PaymentRequest paymentRequest;
      try {
        paymentRequest = await _detectBitcoinStringUsecase.execute(
          data: sanitizedText,
        );
        if (generation != _transactionGeneration) return;
      } catch (e) {
        if (generation != _transactionGeneration) return;
        final failure = SwapInvalidExternalAddressFailure(
          expectsBitcoin: fromWallet.isLiquid == true,
        );
        emit(
          state.copyWith(
            externalAddress: sanitizedText,
            externalAddressError: failure,
          ),
        );
        return;
      }

      try {
        String address = '';
        int? bip21AmountSat;

        if (paymentRequest.isBip21) {
          final bip21 = paymentRequest as Bip21PaymentRequest;
          address = bip21.address;
          bip21AmountSat = bip21.amountSat;

          if (fromWallet.isLiquid) {
            if (bip21.network is! BitcoinNetwork) {
              emit(
                state.copyWith(
                  externalAddress: sanitizedText,
                  externalAddressError: const SwapInvalidExternalAddressFailure(
                    expectsBitcoin: true,
                  ),
                ),
              );
              return;
            }
          } else {
            if (bip21.network is! LiquidNetwork) {
              emit(
                state.copyWith(
                  externalAddress: sanitizedText,
                  externalAddressError: const SwapInvalidExternalAddressFailure(
                    expectsBitcoin: false,
                  ),
                ),
              );
              return;
            }
          }
        } else {
          if (fromWallet.isLiquid) {
            if (!paymentRequest.isBitcoinAddress) {
              emit(
                state.copyWith(
                  externalAddress: sanitizedText,
                  externalAddressError: const SwapInvalidExternalAddressFailure(
                    expectsBitcoin: true,
                  ),
                ),
              );
              return;
            }
            final bitcoinAddress = paymentRequest as BitcoinPaymentRequest;
            address = bitcoinAddress.address;
          } else {
            if (!paymentRequest.isLiquidAddress) {
              emit(
                state.copyWith(
                  externalAddress: sanitizedText,
                  externalAddressError: const SwapInvalidExternalAddressFailure(
                    expectsBitcoin: false,
                  ),
                ),
              );
              return;
            }
            final liquidAddress = paymentRequest as LiquidPaymentRequest;
            address = liquidAddress.address;
          }
        }

        final bip21AmountText = bip21AmountSat == null
            ? null
            : Sats.fromInt(bip21AmountSat).toBitcoinText(state.bitcoinUnit);

        emit(
          state.copyWith(
            externalAddress: address,
            externalAddressError: null,
            receiveExactAmount:
                // ignore: avoid_bool_literals_in_conditional_expressions
                bip21AmountSat != null ? true : state.receiveExactAmount,
            amount: bip21AmountText ?? state.amount,
            maxSelected: bip21AmountSat == null ? state.maxSelected : false,
            amountConversion: bip21AmountSat == null
                ? state.amountConversion
                : null,
            amountEntryValid: bip21AmountSat == null
                ? state.amountEntryValid
                : true,
          ),
        );
      } catch (e) {
        final failure = SwapInvalidExternalAddressFailure(
          expectsBitcoin: fromWallet.isLiquid == true,
        );
        emit(
          state.copyWith(
            externalAddress: sanitizedText,
            externalAddressError: failure,
          ),
        );
        return;
      }
    } catch (e) {
      final sanitizedText = event.address.trim().replaceAll(
        RegExp(r'^["\"]+|["\"]+$'),
        '',
      );
      final fromWallet = state.fromWallet;
      final failure = SwapInvalidExternalAddressFailure(
        expectsBitcoin: fromWallet?.isLiquid == true,
      );
      emit(
        state.copyWith(
          externalAddress: sanitizedText,
          externalAddressError: failure,
        ),
      );
    }
  }

  Future<void> _onReceiveExactAmountToggled(
    TransferReceiveExactAmountToggled event,
    Emitter<TransferState> emit,
  ) async {
    if (event.enabled && state.isMaxSelected) {
      // Max send and exact receivable are mutually exclusive.
      return;
    }
    if (state.receiveExactAmount == event.enabled) return;
    emit(state.copyWith(receiveExactAmount: event.enabled));
    _invalidateTransactionContract(emit);
  }

  Future<void> _onReplaceByFeeChanged(
    TransferReplaceByFeeChanged event,
    Emitter<TransferState> emit,
  ) async {
    if (state.replaceByFee == event.replaceByFee) return;
    emit(state.copyWith(replaceByFee: event.replaceByFee));
    _clearBitcoinFeePreviews(emit);
    await _rebuildTransaction(emit);
  }

  Future<void> _onUtxosSelected(
    TransferUtxosSelected event,
    Emitter<TransferState> emit,
  ) async {
    if (_coinSelectionUnavailable(state)) return;
    final wasMaxSelected = state.isMaxSelected;
    // The UTXO set is an unordered selection — compare as sets so a
    // re-emit of the same set (different list order) doesn't invalidate.
    final previousOutpoints = state.selectedUtxos
        .map((utxo) => utxo.outpoint)
        .toSet();
    final nextOutpoints = event.utxos.map((utxo) => utxo.outpoint).toSet();
    final utxosChanged = !setEquals(previousOutpoints, nextOutpoints);
    emit(
      state.copyWith(
        selectedUtxos: event.utxos,
        signedPsbt: utxosChanged ? '' : state.signedPsbt,
        buildTransactionException: utxosChanged
            ? null
            : state.buildTransactionException,
      ),
    );
    if (!utxosChanged) return;

    var generation = ++_transactionGeneration;
    if (wasMaxSelected) {
      _invalidateTransactionContract(emit);
    } else {
      _clearBitcoinFeePreviews(emit);
    }
    generation = _transactionGeneration;
    final fromWallet = state.fromWallet;
    if (fromWallet != null) {
      final maxAmountSat = await getMaxAmountSat(fromWallet);
      if (generation != _transactionGeneration) return;
      emit(
        state.copyWith(
          maxAmountSat: maxAmountSat,
          amount: wasMaxSelected && maxAmountSat != null
              ? Sats.fromInt(maxAmountSat).toBitcoinText(state.bitcoinUnit)
              : state.amount,
        ),
      );
    }
    await _rebuildTransaction(emit);
  }

  Future<void> _onLoadUtxos(
    TransferLoadUtxos event,
    Emitter<TransferState> emit,
  ) async {
    final wallet = state.fromWallet;
    if (wallet == null || wallet.isLiquid || wallet.isSource) return;
    try {
      final List<Coin> utxos;
      switch (await _getCoinsUsecase.execute(wallet.key)) {
        case Ok(:final value):
          // These are only picker candidates. Spend validates the selection
          // against the committed local revision before building.
          utxos = value.toList(growable: false);
        case Err(:final failure):
          if (state.fromWallet?.key != wallet.key) return;
          _emitSelectionUnavailable(emit);
          emit(state.copyWith(utxos: null));
          log.warning('Error loading UTXOs (${failure.runtimeType})');
          return;
      }
      if (state.fromWallet?.key != wallet.key) return;
      final recovered = _coinSelectionUnavailable(state);
      // A wallet sync can change the available coins; any cached preview PSBT
      // was built against the prior set, so drop it — otherwise a sync landing
      // mid-flow could leave a stale PSBT staged for broadcast. Guarded so a
      // no-op refresh doesn't needlessly re-shimmer. Mirrors SendCubit.loadUtxos.
      final utxosChanged = !setEquals(
        (state.utxos ?? const <Coin>[]).toSet(),
        utxos.toSet(),
      );
      final spendableOutpoints = utxos
          .where((utxo) => !utxo.frozen)
          .map((utxo) => utxo.outpoint)
          .toSet();
      final selectionInvalid =
          state.selectedUtxos.isNotEmpty &&
          state.selectedUtxos.any(
            (utxo) => !spendableOutpoints.contains(utxo.outpoint),
          );
      if (selectionInvalid) _transactionGeneration++;
      emit(
        state.copyWith(
          utxos: utxos,
          signedPsbt: selectionInvalid ? '' : state.signedPsbt,
          buildTransactionException: selectionInvalid
              ? BuildTransactionException(selectedCoinsUnavailableCode)
              : recovered
              ? null
              : state.buildTransactionException,
        ),
      );
      if (utxosChanged) _clearBitcoinFeePreviews(emit);
    } catch (e) {
      log.severe(
        message: 'Error loading UTXOs',
        error: e.runtimeType,
        trace: StackTrace.current,
      );
    }
  }

  Future<void> _onFeeOptionSelected(
    TransferFeeOptionSelected event,
    Emitter<TransferState> emit,
  ) async {
    // Clears any in-flight custom-fee arm — picking a preset is itself a
    // commit, no rollback needed.
    final updatedState = state.copyWith(
      selectedFeeOption: event.feeSelection,
      armPriorSelection: null,
      armPriorCustomFee: null,
    );
    emit(updatedState);
    await _rebuildTransactionWithState(emit, updatedState);
  }

  Future<void> _onCustomFeeChanged(
    TransferCustomFeeChanged event,
    Emitter<TransferState> emit,
  ) async {
    // Real commit — discard the arm snapshot and rebuild.
    final updatedState = state.copyWith(
      customFee: event.fee,
      selectedFeeOption: FeeSelection.custom,
      armPriorSelection: null,
      armPriorCustomFee: null,
    );
    emit(updatedState);
    await _rebuildTransactionWithState(emit, updatedState);
  }

  /// See [TransferEvent.customFeeArmed]. Snapshots the pre-arm selection on
  /// the first call so [_onCustomFeeDisarmed] can roll back. Subsequent calls
  /// only update `customFee` — snapshot stays pinned to the pre-arm state.
  Future<void> _onCustomFeeArmed(
    TransferCustomFeeArmed event,
    Emitter<TransferState> emit,
  ) async {
    // Mirrors SendCubit.armCustomFee — clear the cached custom-slot
    // PSBT (it was built for the OLD typed rate) so commit can't reuse
    // it. Without this, dismissing within the debounce window would
    // broadcast the previous rate's PSBT while showing the new rate.
    // Same divergence class the PR fixes elsewhere.
    //
    // Bump the epoch so an in-flight preview for the prior rate (which
    // captured the old epoch) is discarded on return instead of
    // overwriting the slot for the new rate.
    _bitcoinPreviewEpoch++;
    final cleared = state.feePreviewCache.withSlot(
      FeeSelection.custom,
      const BitcoinFeePreviewSlot(),
    );
    if (state.armPriorSelection == null) {
      emit(
        state.copyWith(
          armPriorSelection: state.selectedFeeOption,
          armPriorCustomFee: state.customFee,
          selectedFeeOption: FeeSelection.custom,
          customFee: event.fee,
          bitcoinAbsoluteFeesSat: null,
          feePreviewCache: cleared,
        ),
      );
    } else {
      emit(
        state.copyWith(
          customFee: event.fee,
          bitcoinAbsoluteFeesSat: null,
          feePreviewCache: cleared,
        ),
      );
    }
  }

  /// See [TransferEvent.customFeeDisarmed]. No-op if no arm is active.
  Future<void> _onCustomFeeDisarmed(
    TransferCustomFeeDisarmed event,
    Emitter<TransferState> emit,
  ) async {
    if (state.armPriorSelection == null) return;
    emit(
      state.copyWith(
        selectedFeeOption: state.armPriorSelection!,
        customFee: state.armPriorCustomFee,
        armPriorSelection: null,
        armPriorCustomFee: null,
      ),
    );
  }

  /// See [TransferEvent.customFeeFinalized]. If armed and the typed rate
  /// is above the 0.1 sat/vB floor → commit via [_onCustomFeeChanged];
  /// otherwise roll back. No-op if not armed (user never typed in the
  /// custom field).
  Future<void> _onCustomFeeFinalized(
    TransferCustomFeeFinalized event,
    Emitter<TransferState> emit,
  ) async {
    if (state.armPriorSelection == null) return;
    final fee = state.customFee;
    final txSize = state.bitcoinTxSize ?? 140;
    if (fee != null &&
        fee.aboveMinRelay(
          txSize: txSize,
          floorSatPerKwu: state.bitcoinNetworkFees?.minRelay.satPerKwu,
        )) {
      await _onCustomFeeChanged(TransferCustomFeeChanged(fee), emit);
    } else {
      await _onCustomFeeDisarmed(const TransferCustomFeeDisarmed(), emit);
    }
  }

  /// Builds an unsigned PSBT at the typed rate via
  /// [PreviewBitcoinFeeUsecase] and writes the resulting slot into the
  /// shared [BitcoinFeePreviewCache]. Mirrors
  /// `SendCubit.previewBitcoinCustomFee` — debounced from the widget.
  Future<void> _onCustomFeePreviewRequested(
    TransferCustomFeePreviewRequested event,
    Emitter<TransferState> emit,
  ) async {
    final from = state.fromWallet;
    if (from == null || from.isLiquid || from.isSource) return;
    final shape = _previewBitcoinShape();
    if (shape == null) return;
    emit(
      state.copyWith(
        feePreviewCache: state.feePreviewCache.copyWith(customLoading: true),
      ),
    );
    final epoch = _bitcoinPreviewEpoch;
    final preview = await _spend.previewBitcoinFee(
      walletId: state.fromWallet!.id,
      recipients: [
        if (state.isMaxSelected)
          BitcoinTransactionRecipient.remainder(address: shape.address)
        else
          BitcoinTransactionRecipient.fixed(
            address: shape.address,
            amountSat: Sats.fromInt(shape.amountSat),
          ),
      ],
      networkFee: event.fee,
      replaceByFee: state.replaceByFee,
      selectedInputs: state.selectedUtxos.map((coin) => coin.outpoint).toSet(),
    );
    final slot = _spendPreviews.project(
      preview.fold((value) => value, (_) => null),
    );
    // Discard if an input-shape change emptied the cache mid-build.
    if (epoch != _bitcoinPreviewEpoch) return;
    emit(
      state.copyWith(
        feePreviewCache: state.feePreviewCache
            .withSlot(FeeSelection.custom, slot)
            .copyWith(customLoading: false),
      ),
    );
  }

  /// Three parallel unsigned-PSBT builds for Fastest/Economic/Slow via
  /// [PreviewBitcoinFeePresetsUsecase], which dedupes by rate so a quiet
  /// mempool can't make Slow look more expensive than Economic at the
  /// same rate.
  Future<void> _onPresetFeesPreviewRequested(
    TransferPresetFeesPreviewRequested event,
    Emitter<TransferState> emit,
  ) async {
    final from = state.fromWallet;
    if (from == null || from.isLiquid || from.isSource) return;
    final presets = state.bitcoinNetworkFees;
    if (presets == null) return;
    final shape = _previewBitcoinShape();
    if (shape == null) return;
    emit(
      state.copyWith(
        feePreviewCache: state.feePreviewCache.copyWith(presetsLoading: true),
      ),
    );
    final epoch = _bitcoinPreviewEpoch;
    final previews = await _spend.previewBitcoinFeePresets(
      presets: presets,
      walletId: state.fromWallet!.id,
      recipients: [
        if (state.isMaxSelected)
          BitcoinTransactionRecipient.remainder(address: shape.address)
        else
          BitcoinTransactionRecipient.fixed(
            address: shape.address,
            amountSat: Sats.fromInt(shape.amountSat),
          ),
      ],
      replaceByFee: state.replaceByFee,
      selectedInputs: state.selectedUtxos.map((coin) => coin.outpoint).toSet(),
    );
    final slots = previews.fold(
      (value) => value.map(
        (key, preview) => MapEntry(key, _spendPreviews.project(preview)),
      ),
      (_) => <FeeSelection, BitcoinFeePreviewSlot>{},
    );
    // Discard if an input-shape change emptied the cache mid-build.
    if (epoch != _bitcoinPreviewEpoch) return;
    emit(
      state.copyWith(
        feePreviewCache: state.feePreviewCache.copyWith(
          fastest: slots[FeeSelection.fastest] ?? const BitcoinFeePreviewSlot(),
          economic:
              slots[FeeSelection.economic] ?? const BitcoinFeePreviewSlot(),
          slow: slots[FeeSelection.slow] ?? const BitcoinFeePreviewSlot(),
          presetsLoading: false,
        ),
      ),
    );
  }

  /// Recipient + amount for preview builds — derived from the active
  /// transfer context. Two flows have a usable shape:
  /// - chain swap (state.swap set): use the swap's payment address/amount;
  /// - same-chain transfer: use the destination wallet's receive address
  ///   resolved by the last build and the input amount, mirroring what
  ///   _rebuildTransactionWithState builds.
  /// Returns null when neither is ready.
  ({String address, int amountSat})? _previewBitcoinShape() {
    final swap = state.swap;
    if (swap != null) {
      return (address: swap.paymentAddress, amountSat: swap.paymentAmount);
    }
    if (state.isSameChainTransfer) {
      final receive = state.receiveAddress;
      final amount = state.inputAmountSat;
      if (receive != null && receive.isNotEmpty && amount > 0) {
        return (address: receive, amountSat: amount);
      }
    }
    return null;
  }

  /// Drop every cached preview when input shape changes. The cache is
  /// keyed implicitly by (wallet, address, amount, utxos, rbf); any of
  /// those moving invalidates the cached PSBTs we'd otherwise broadcast.
  void _clearBitcoinFeePreviews(Emitter<TransferState> emit) {
    _bitcoinPreviewEpoch++;
    _transactionGeneration++;
    emit(
      state.copyWith(
        feePreviewCache: BitcoinFeePreviewCache.empty,
        signedPsbt: '',
        isCreatingSwap: false,
        continueClicked: false,
      ),
    );
  }

  /// A contract-shape change makes a prepared remote swap belong to an old
  /// transfer, not merely an old fee/PSBT preview.
  void _invalidateTransactionContract(
    Emitter<TransferState> emit, {
    bool recipientChanged = false,
  }) {
    _clearBitcoinFeePreviews(emit);
    emit(
      state.copyWith(
        swap: null,
        orderSwap: null,
        receiveAddress: recipientChanged ? null : state.receiveAddress,
      ),
    );
  }

  /// Belt-and-suspenders relay-floor re-assert, mirroring
  /// `SendCubit.createTransaction`. The pre-build gate in
  /// [_onCustomFeeFinalized] checks an absolute custom fee against the
  /// *previous* `bitcoinTxSize`; if the real tx is larger, an absolute fee
  /// that cleared that gate can land below the floor at the actual vsize.
  /// Re-checking the freshly built fee against the freshly built vsize closes
  /// the only below-relay-broadcast vector on the swap surface — don't rely on
  /// BDK rejecting sub-minrelay itself.
  bool _builtFeeClearsRelay({
    required TransferState stateToUse,
    required int builtFeeSat,
    required int txSize,
  }) {
    return NetworkFee.absolute(builtFeeSat).aboveMinRelay(
      txSize: txSize,
      floorSatPerKwu: stateToUse.bitcoinNetworkFees?.minRelay.satPerKwu,
    );
  }

  /// Returns the actual recipient amount in [unit] when draining max, since
  /// the estimate uses the source wallet's own script while the real build
  /// pays the destination's script.
  String _builtAmountText(
    PreparedBitcoinSpend prepared, {
    required bool isMaxSend,
    required BitcoinUnit unit,
    required String fallback,
  }) {
    if (!isMaxSend) return fallback;
    final recipientAmount = prepared.recipientAmountsSat.singleOrNull;
    if (recipientAmount == null) return fallback;
    return recipientAmount.toBitcoinText(unit);
  }

  Future<void> _rebuildTransactionWithState(
    Emitter<TransferState> emit,
    TransferState stateToUse,
  ) async {
    if (_coinSelectionUnavailable(stateToUse)) return;
    if (stateToUse.fromWallet == null) return;
    if (!stateToUse.shouldShowAdvancedOptions) return;
    // A lockup whose broadcast is still being confirmed may already be on
    // chain: rebuilding against the same swap could fund it twice.
    if (stateToUse.swap?.hasPendingLockup ?? false) {
      emit(state.copyWith(swapFailure: const SwapLockupPendingFailure()));
      return;
    }
    if (stateToUse.signedPsbt.isEmpty &&
        stateToUse.swap == null &&
        !stateToUse.isSameChainTransfer) {
      return;
    }

    final generation = ++_transactionGeneration;
    emit(
      stateToUse.copyWith(
        signedPsbt: '',
        buildTransactionException: null,
        swapFailure: null,
      ),
    );

    try {
      final fromWallet = stateToUse.fromWallet!;
      if (fromWallet.isLiquid) return;

      // Reuse the modal-preview PSBT for the user's selected fee tile.
      // BDK's coin selection is randomized — rebuilding here would
      // broadcast a different fee than the modal displayed.
      final cachedSlot = stateToUse.feePreviewCache.slotFor(
        stateToUse.selectedFeeOption,
      );
      final cached = _spendPreviews.prepared(cachedSlot);
      if (cached != null && stateToUse.selectedUtxos.isNotEmpty) {
        final selected = await _spend.validateBitcoinSelection(
          walletId: fromWallet.id,
          selectedInputs: stateToUse.selectedUtxos
              .map((coin) => coin.outpoint)
              .toSet(),
        );
        if (generation != _transactionGeneration) return;
        if (selected case Err(:final failure)) {
          if (failure is SpendUnavailableFailure) {
            emit(state.copyWith(swapFailure: _spendFailure(failure)));
          } else {
            _emitSelectionUnavailable(emit);
          }
          return;
        }
      }
      if (stateToUse.isSameChainTransfer) {
        final receiveAddress = stateToUse.receiveAddress;
        if (receiveAddress == null || receiveAddress.isEmpty) return;

        final inputAmountSat = stateToUse.inputAmountSat;
        final isMaxSend = stateToUse.isMaxSelected;
        final selectedFee =
            stateToUse.selectedFee ?? stateToUse.bitcoinNetworkFees!.fastest;

        final preparation = cached != null
            ? Ok<PreparedBitcoinSpend, SpendFailure>(cached)
            : await _spend.prepareBitcoin(
                walletId: fromWallet.id,
                recipients: [
                  if (isMaxSend)
                    BitcoinTransactionRecipient.remainder(
                      address: receiveAddress,
                    )
                  else
                    BitcoinTransactionRecipient.fixed(
                      address: receiveAddress,
                      amountSat: Sats.fromInt(inputAmountSat),
                    ),
                ],
                networkFee: selectedFee,

                selectedInputs: stateToUse.selectedUtxos
                    .map((coin) => coin.outpoint)
                    .toSet(),
                replaceByFee: stateToUse.replaceByFee,
              );
        if (generation != _transactionGeneration) return;
        final PreparedBitcoinSpend unsignedPsbtAndTxSize;
        switch (preparation) {
          case Ok(:final value):
            unsignedPsbtAndTxSize = value;
          case Err(failure: final SpendUnavailableFailure failure):
            emit(state.copyWith(swapFailure: _spendFailure(failure)));
            return;
          case Err(:final failure):
            emit(
              stateToUse.copyWith(
                signedPsbt: '',
                buildTransactionException: BuildTransactionException(
                  failure is SpendSelectedInputsUnavailableFailure ||
                          (failure is SpendNoSpendableInputsFailure &&
                              stateToUse.selectedUtxos.isNotEmpty)
                      ? selectedCoinsUnavailableCode
                      : failure is SpendInsufficientFundsFailure &&
                            stateToUse.selectedUtxos.isNotEmpty
                      ? selectedCoinsInsufficientCode
                      : transactionRebuildFailedCode,
                ),
              ),
            );
            return;
        }

        final signedPsbtAndTxSizeResult = await _spend.signBitcoin(
          prepared: unsignedPsbtAndTxSize,
        );
        if (generation != _transactionGeneration) return;
        final SignedBitcoinSpend signedPsbtAndTxSize;
        switch (signedPsbtAndTxSizeResult) {
          case Ok(:final value):
            signedPsbtAndTxSize = value;
          case Err(:final failure):
            emit(state.copyWith(swapFailure: _spendFailure(failure)));
            return;
        }

        final bitcoinAbsoluteFeesSat = unsignedPsbtAndTxSize.fee.value.toInt();
        if (generation != _transactionGeneration) return;

        if (!_builtFeeClearsRelay(
          stateToUse: stateToUse,
          builtFeeSat: bitcoinAbsoluteFeesSat,
          txSize: signedPsbtAndTxSize.txSize,
        )) {
          log.warning(
            'Rebuild aborted — built fee $bitcoinAbsoluteFeesSat sats at '
            '${signedPsbtAndTxSize.txSize} vbytes is below the relay floor',
          );
          emit(
            stateToUse.copyWith(
              signedPsbt: '',
              buildTransactionException: BuildTransactionException(
                'built_fee_below_relay_floor',
              ),
            ),
          );
          return;
        }

        emit(
          stateToUse.copyWith(
            signedPsbt: signedPsbtAndTxSize.signedTransaction,
            bitcoinSignature: signedPsbtAndTxSize,
            bitcoinAbsoluteFeesSat: bitcoinAbsoluteFeesSat,
            bitcoinTxSize: signedPsbtAndTxSize.txSize,
            buildTransactionException: null,
            amount: _builtAmountText(
              unsignedPsbtAndTxSize,
              isMaxSend: isMaxSend,
              unit: stateToUse.bitcoinUnit,
              fallback: stateToUse.amount,
            ),
          ),
        );
      } else if (stateToUse.swap case final ChainSwap swap) {
        final orderSwap = stateToUse.orderSwap;
        final inputAmountSat = stateToUse.inputAmountSat;
        final isMaxSend =
            stateToUse.maxAmountSat != null &&
            inputAmountSat == stateToUse.maxAmountSat;
        final selectedFee =
            stateToUse.selectedFee ?? stateToUse.bitcoinNetworkFees!.fastest;

        final preparation = cached != null
            ? Ok<PreparedBitcoinSpend, SpendFailure>(cached)
            : await _spend.prepareBitcoin(
                walletId: fromWallet.id,
                recipients: [
                  if (isMaxSend)
                    BitcoinTransactionRecipient.remainder(
                      address: swap.paymentAddress,
                    )
                  else
                    BitcoinTransactionRecipient.fixed(
                      address: swap.paymentAddress,
                      amountSat: Sats.fromInt(swap.paymentAmount),
                    ),
                ],
                networkFee: selectedFee,

                selectedInputs: stateToUse.selectedUtxos
                    .map((coin) => coin.outpoint)
                    .toSet(),
                replaceByFee: stateToUse.replaceByFee,
              );
        if (generation != _transactionGeneration) return;
        final PreparedBitcoinSpend unsignedPsbtAndTxSize;
        switch (preparation) {
          case Ok(:final value):
            unsignedPsbtAndTxSize = value;
          case Err(failure: final SpendUnavailableFailure failure):
            emit(state.copyWith(swapFailure: _spendFailure(failure)));
            return;
          case Err(:final failure):
            emit(
              stateToUse.copyWith(
                signedPsbt: '',
                buildTransactionException: BuildTransactionException(
                  failure is SpendSelectedInputsUnavailableFailure ||
                          (failure is SpendNoSpendableInputsFailure &&
                              stateToUse.selectedUtxos.isNotEmpty)
                      ? selectedCoinsUnavailableCode
                      : failure is SpendInsufficientFundsFailure &&
                            stateToUse.selectedUtxos.isNotEmpty
                      ? selectedCoinsInsufficientCode
                      : transactionRebuildFailedCode,
                ),
              ),
            );
            return;
        }

        if (await _verifyChainSwapAmountSendUsecase.execute(
              psbtOrPset: unsignedPsbtAndTxSize.unsignedPsbt,
              swap: swap,
              wallet: fromWallet.key,
            )
            case Err()) {
          if (generation != _transactionGeneration) return;
          emit(
            stateToUse.copyWith(
              signedPsbt: '',
              buildTransactionException: BuildTransactionException(
                transactionRebuildFailedCode,
              ),
            ),
          );
          return;
        }
        if (generation != _transactionGeneration) return;

        final signedPsbtAndTxSizeResult = await _spend.signBitcoin(
          prepared: unsignedPsbtAndTxSize,
        );
        if (generation != _transactionGeneration) return;
        final SignedBitcoinSpend signedPsbtAndTxSize;
        switch (signedPsbtAndTxSizeResult) {
          case Ok(:final value):
            signedPsbtAndTxSize = value;
          case Err(:final failure):
            emit(state.copyWith(swapFailure: _spendFailure(failure)));
            return;
        }

        final bitcoinAbsoluteFeesSat = unsignedPsbtAndTxSize.fee.value.toInt();
        if (generation != _transactionGeneration) return;

        if (!_builtFeeClearsRelay(
          stateToUse: stateToUse,
          builtFeeSat: bitcoinAbsoluteFeesSat,
          txSize: signedPsbtAndTxSize.txSize,
        )) {
          log.warning(
            'Rebuild aborted — built fee $bitcoinAbsoluteFeesSat sats at '
            '${signedPsbtAndTxSize.txSize} vbytes is below the relay floor',
          );
          emit(
            stateToUse.copyWith(
              signedPsbt: '',
              buildTransactionException: BuildTransactionException(
                'built_fee_below_relay_floor',
              ),
            ),
          );
          return;
        }

        OrderSwapRecord? prepared;
        if (orderSwap != null) {
          final replaceResult = await _orders.replacePreparedPayin(
            localId: orderSwap.localId,
            signedTransaction: signedPsbtAndTxSize.signedTransaction,
            isPsbt: true,
          );
          if (generation != _transactionGeneration) return;
          switch (replaceResult) {
            case Ok(:final value):
              prepared = value;
            case Err(:final failure):
              emit(
                stateToUse.copyWith(
                  signedPsbt: '',
                  buildTransactionException: BuildTransactionException(
                    failure.logMessage ?? failure.runtimeType.toString(),
                  ),
                ),
              );
              return;
          }
        }

        emit(
          stateToUse.copyWith(
            swap: swap.copyWith(
              fees: swap.fees?.copyWith(lockupFee: bitcoinAbsoluteFeesSat),
            ),
            orderSwap: prepared,
            signedPsbt: signedPsbtAndTxSize.signedTransaction,
            bitcoinSignature: signedPsbtAndTxSize,
            bitcoinAbsoluteFeesSat: bitcoinAbsoluteFeesSat,
            bitcoinTxSize: signedPsbtAndTxSize.txSize,
            buildTransactionException: null,
          ),
        );
      }
    } catch (e) {
      if (generation != _transactionGeneration) return;
      log.severe(
        message: 'Error rebuilding transaction',
        error: e.runtimeType,
        trace: StackTrace.current,
      );
      emit(
        stateToUse.copyWith(
          signedPsbt: '',
          buildTransactionException: BuildTransactionException(
            e is BuildTransactionException
                ? e.message
                : transactionRebuildFailedCode,
          ),
        ),
      );
    }
  }

  Future<void> _rebuildTransaction(Emitter<TransferState> emit) async {
    await _rebuildTransactionWithState(emit, state);
  }

  Future<void> _onConfirmed(
    TransferConfirmed event,
    Emitter<TransferState> emit,
  ) async {
    final rejectedPayin = _rejectedOrderPayin;
    _rejectedOrderPayin = null;
    emit(
      state.copyWith(
        txId: '',
        isConfirming: true,
        confirmTransactionException: null,
        swapFailure: null,
      ),
    );
    try {
      if (event.externalTxId case final externalTxId?) {
        final fromWallet = state.fromWallet;
        if (fromWallet == null || !fromWallet.isSource) return;
        final toWallet = state.toWallet;
        if (state.swap case final ChainSwap swap
            when !state.isSameChainTransfer) {
          final recorded = await _recordSwapLockupUsecase.execute(
            swapId: swap.id,
            txid: externalTxId,
            lockupFeeSat: null,
          );
          emit(
            state.copyWith(
              swap: switch (recorded) {
                Ok(value: final ChainSwap funded) => funded,
                _ => swap.copyWith(
                  status: SwapStatus.paid,
                  sendTxid: externalTxId,
                ),
              },
              txId: externalTxId,
            ),
          );
          final targetId = (toWallet != null && !toWallet.isDestination)
              ? toWallet.id
              : swap.receiveWalletId;
          if (targetId != null) unawaited(_syncWalletAfterBroadcast(targetId));
        } else if (state.isSameChainTransfer) {
          unawaited(
            _syncWalletsAfterBroadcast([
              fromWallet.id,
              if (toWallet != null) toWallet.id,
            ]),
          );
          emit(state.copyWith(txId: externalTxId));
        }
        return;
      }

      final signedPsbt = state.signedPsbt;
      if (signedPsbt.isEmpty) return;

      final fromWallet = state.fromWallet;
      if (fromWallet == null) {
        emit(state.copyWith(swapFailure: const SwapInvalidStateFailure()));
        return;
      }
      final toWallet = state.toWallet;
      if (!fromWallet.isLiquid && state.selectedUtxos.isNotEmpty) {
        final selected = await _spend.validateBitcoinSelection(
          walletId: fromWallet.id,
          selectedInputs: state.selectedUtxos
              .map((coin) => coin.outpoint)
              .toSet(),
        );
        if (selected case Err(:final failure)) {
          if (failure is SpendUnavailableFailure) {
            emit(state.copyWith(swapFailure: _spendFailure(failure)));
          } else {
            _emitSelectionUnavailable(emit);
          }
          return;
        }
      }

      String txId;
      final orderSwap = state.orderSwap;
      if (orderSwap != null) {
        if (orderSwap.localStatus == OrderSwapLocalStatus.broadcastUnknown) {
          final refreshResult = await _orders.refreshOrder(orderSwap.localId);
          if (refreshResult case Err(:final failure)) {
            emit(state.copyWith(swapFailure: failure));
            return;
          }
          final refreshed =
              (refreshResult as Ok<OrderSwapRecord, SwapFailure>).value;
          if (rejectedPayin == null || !rejectedPayin.allows(refreshed)) {
            emit(state.copyWith(orderSwap: refreshed));
            return;
          }
          emit(state.copyWith(orderSwap: refreshed));
        }
        if (!fromWallet.isLiquid) {
          final admission = await _checkSwapSpendAdmissionUsecase.execute(
            fromWallet.key,
          );
          if (admission case Err(:final failure)) {
            emit(state.copyWith(swapFailure: failure));
            return;
          }
        }
        // Admission can change after this pre-check. The gated broadcast is
        // authoritative; a refusal there must preserve broadcast uncertainty.
        final broadcastStartResult = await _orders.markBroadcastUnknown(
          orderSwap.localId,
          requireReady:
              orderSwap.localStatus == OrderSwapLocalStatus.readyToBroadcast,
        );
        if (broadcastStartResult case Err(:final failure)) {
          emit(state.copyWith(swapFailure: failure));
          return;
        }
        final broadcasting =
            (broadcastStartResult as Ok<OrderSwapRecord, SwapFailure>).value;
        final latestOrder = state.orderSwap;
        if (latestOrder == null ||
            latestOrder.localId != orderSwap.localId ||
            latestOrder.hasFundsMoved ||
            latestOrder.localStatus.isTerminal ||
            latestOrder.localStatus == OrderSwapLocalStatus.payinBroadcast ||
            latestOrder.localStatus == OrderSwapLocalStatus.payoutInProgress ||
            latestOrder.order?.payinStatus.trim().toLowerCase() ==
                'completed') {
          return;
        }
        if (orderSwap.localStatus == OrderSwapLocalStatus.broadcastUnknown &&
            (rejectedPayin == null || !rejectedPayin.allows(broadcasting))) {
          emit(state.copyWith(orderSwap: broadcasting));
          return;
        }
        // Persisted uncertainty remains conservative even if admission refuses:
        // an earlier submission may still be awaiting observation.
        emit(state.copyWith(orderSwap: broadcasting));
        final signedPayin = broadcasting.signedPayinTransaction;
        final payinIsPsbt = broadcasting.payinIsPsbt;
        if (signedPayin == null || payinIsPsbt == null) {
          emit(state.copyWith(swapFailure: const SwapInvalidStateFailure()));
          return;
        }
        final order = broadcasting.order;
        if (order == null ||
            broadcasting.sourceWalletId != fromWallet.id ||
            broadcasting.network != fromWallet.network ||
            payinIsPsbt == fromWallet.isLiquid) {
          emit(state.copyWith(swapFailure: const SwapInvalidStateFailure()));
          return;
        }
        final live = await _broadcastPrepared(
          signedPayin,
          liquid: fromWallet.isLiquid,
        );
        final result =
            live is Err<SpendBroadcastReceipt, SpendFailure> &&
                live.failure is SpendInvalidRequestFailure
            ? fromWallet.isLiquid
                  ? await _spend.resumeLiquidPayin(
                      signedPset: signedPayin,
                      walletId: fromWallet.id,
                      network: fromWallet.network as LiquidNetwork,
                      address: order.payinAddress,
                      amount: Sats(order.payinAmountSat),
                    )
                  : await _spend.resumeBitcoinPayin(
                      signedPsbt: signedPayin,
                      walletId: fromWallet.id,
                      network: fromWallet.network as BitcoinNetwork,
                      address: order.payinAddress,
                      amount: Sats(order.payinAmountSat),
                    )
            : live;
        switch (result) {
          case Ok(:final value):
            txId = value.txid;
          case Err(:final failure):
            final proof = RejectedOrderPayin.fromFirstAttempt(
              orderSwap,
              failure,
            );
            if (proof?.allows(state.orderSwap) ?? false) {
              _rejectedOrderPayin = proof;
            }
            emit(state.copyWith(swapFailure: _spendFailure(failure)));
            return;
        }
        final broadcastResult = await _orders.markPayinBroadcast(
          localId: orderSwap.localId,
          transactionId: txId,
        );
        if (broadcastResult case Err(:final failure)) {
          emit(state.copyWith(swapFailure: failure, txId: txId));
          return;
        }
        final broadcast =
            (broadcastResult as Ok<OrderSwapRecord, SwapFailure>).value;
        final displaySwap = state.swap as ChainSwap;
        emit(
          state.copyWith(
            orderSwap: broadcast,
            swap: displaySwap.copyWith(status: SwapStatus.paid, sendTxid: txId),
            txId: txId,
          ),
        );
        unawaited(_syncWalletAfterBroadcast(fromWallet.id));
        return;
      } else if (state.swap case final ChainSwap swap
          when !state.isSameChainTransfer) {
        if (swap.pendingLockupTx?.isNotEmpty ?? false) {
          emit(state.copyWith(swapFailure: const SwapLockupPendingFailure()));
          return;
        }
        if (!fromWallet.isLiquid) {
          final admission = await _checkSwapSpendAdmissionUsecase.execute(
            fromWallet.key,
          );
          if (admission case Err(:final failure)) {
            emit(state.copyWith(swapFailure: failure));
            return;
          }
        }
        // Stored before the broadcast so an unclear outcome is settled from
        // this exact transaction and the swap can never be funded twice.
        switch (await _recordPendingSwapLockupUsecase.execute(
          swapId: swap.id,
          signedTx: signedPsbt,
        )) {
          case Ok(value: final ChainSwap pending):
            emit(state.copyWith(swap: pending));
          case Ok():
            break;
          case Err():
            emit(
              state.copyWith(
                swapFailure: const SwapInvalidStateFailure(
                  'lockup not stored before broadcast',
                ),
              ),
            );
            return;
        }
        switch (await _broadcastPrepared(
          signedPsbt,
          liquid: fromWallet.isLiquid,
        )) {
          case Ok(:final value):
            txId = value.txid;
          case Err(:final failure):
            final swapFailure = switch (failure) {
              SpendBroadcastRejectedFailure() ||
              SpendDeveloperAuthorizationFailure() ||
              SpendUnavailableFailure() ||
              SpendInvalidRequestFailure() => _spendFailure(failure),
              _ => const SwapLockupPendingFailure(),
            };
            // A Liquid I/O error can occur after LWK submitted the lockup.
            // Only a definite refusal can make this swap safe to fund again.
            if (swap.pendingLockupTx == null &&
                swapFailure is! SwapLockupPendingFailure) {
              final _ = await _dropPendingSwapLockupUsecase.execute(swap.id);
            }
            emit(state.copyWith(swapFailure: swapFailure));
            return;
        }
        final recorded = await _recordSwapLockupUsecase.execute(
          swapId: swap.id,
          txid: txId,
          lockupFeeSat: state.absoluteFees,
        );
        emit(
          state.copyWith(
            swap: switch (recorded) {
              Ok(value: final ChainSwap funded) => funded,
              _ => swap.copyWith(status: SwapStatus.paid, sendTxid: txId),
            },
            txId: txId,
          ),
        );
        unawaited(_syncWalletAfterBroadcast(fromWallet.id));
        return;
      } else if (state.isSameChainTransfer) {
        switch (await _broadcastPrepared(signedPsbt, liquid: false)) {
          case Ok(:final value):
            txId = value.txid;
          case Err(:final failure):
            emit(state.copyWith(swapFailure: _spendFailure(failure)));
            return;
        }
        unawaited(
          _syncWalletsAfterBroadcast([
            fromWallet.id,
            if (toWallet != null) toWallet.id,
          ]),
        );
      } else {
        return;
      }
      emit(state.copyWith(txId: txId));
    } catch (e) {
      emit(
        state.copyWith(
          confirmTransactionException: null,
          swapFailure: _swapFailureFromException(e),
        ),
      );
    } finally {
      emit(state.copyWith(isConfirming: false));
    }
  }

  // Pre-broadcast confirmation validation failed: the staged selection can no
  // longer be spent as previewed, so drop the fee previews and surface the
  // unavailable-selection error for the user to re-review.
  void _emitSelectionUnavailable(Emitter<TransferState> emit) {
    _clearBitcoinFeePreviews(emit);
    emit(
      state.copyWith(
        buildTransactionException: BuildTransactionException(
          selectedCoinsUnavailableCode,
        ),
      ),
    );
  }

  bool _coinSelectionUnavailable(TransferState state) =>
      state.utxos == null &&
      state.buildTransactionException?.message == selectedCoinsUnavailableCode;

  Future<void> _syncWalletAfterBroadcast(String walletId) async {
    final wallet = [state.fromWallet, state.toWallet, ...state.wallets]
        .whereType<SwapWallet>()
        .where((wallet) => wallet.id == walletId)
        .firstOrNull;
    if (wallet == null) return;
    try {
      if (wallet.source case final source?) {
        await source.synchronize();
        return;
      }
      if (wallet.destination case final destination?) {
        await destination.synchronize();
        return;
      }
      if (await _synchronizeWallet(wallet.key) case Err()) {
        log.warning('Failed to sync wallet after transfer broadcast');
      }
    } catch (_) {
      log.warning('Failed to sync wallet after transfer broadcast');
    }
  }

  Future<void> _syncWalletsAfterBroadcast(List<String> walletIds) async {
    for (final walletId in walletIds) {
      await _syncWalletAfterBroadcast(walletId);
    }
  }

  void _onModeChanged() =>
      isClosed ? null : add(const TransferEvent.modeChanged());

  Future<void> _onModeChangedEvent(
    TransferModeChanged event,
    Emitter<TransferState> emit,
  ) async {
    final sendingOff = _sendingOff?.value ?? false;
    final receivingOff = _receivingOff?.value ?? false;
    if (sendingOff == state.sendingOff && receivingOff == state.receivingOff) {
      return;
    }
    var from = state.fromWallet;
    var to = state.toWallet;
    final keepPair =
        from != null &&
        to != null &&
        !state.sendToExternal &&
        _isAllowedPair(
          from,
          to,
          sendingOff: sendingOff,
          receivingOff: receivingOff,
        );
    if (!keepPair) {
      if (from == null || !_isAllowedSource(from, sendingOff: sendingOff)) {
        (from, to) = _defaultPair(
          state.wallets,
          sendingOff: sendingOff,
          receivingOff: receivingOff,
        );
      } else if (to == null ||
          !to.canReceiveFrom(from, receivingOff: receivingOff)) {
        to = _pickToFor(from, state.wallets, receivingOff: receivingOff);
        if (to == null) {
          (from, to) = _defaultPair(
            state.wallets,
            sendingOff: sendingOff,
            receivingOff: receivingOff,
          );
        }
      }
    }
    final changed = from != state.fromWallet || to != state.toWallet;
    final clearSourceMax = (from?.isSource ?? false) && state.maxSelected;
    emit(
      state.copyWith(
        sendingOff: sendingOff,
        receivingOff: receivingOff,
        fromWallet: from,
        toWallet: to,
        maxAmountSat: changed ? null : state.maxAmountSat,
        maxSelected: (from?.isSource ?? false) ? false : state.maxSelected,
        amount: clearSourceMax ? '' : state.amount,
      ),
    );
    if (!changed) return;
    _invalidateTransactionContract(emit, recipientChanged: true);
    final max = from == null ? null : await getMaxAmountSat(from);
    if (!emit.isDone && max != null) emit(state.copyWith(maxAmountSat: max));
  }

  bool _isAllowedSource(SwapWallet w, {bool? sendingOff}) =>
      w.canSendWhen(sendingOff: sendingOff ?? state.sendingOff);

  SwapWallet? _pickToFor(
    SwapWallet from,
    List<SwapWallet> wallets, {
    bool? receivingOff,
  }) {
    final off = receivingOff ?? state.receivingOff;
    final ok = wallets.where((w) => w.canReceiveFrom(from, receivingOff: off));
    return ok.where((w) => !w.isDestination && w.isDefault).firstOrNull ??
        ok.where((w) => !w.isDestination).firstOrNull ??
        ok.firstOrNull;
  }

  (SwapWallet?, SwapWallet?) _defaultPair(
    List<SwapWallet> wallets, {
    required bool sendingOff,
    required bool receivingOff,
  }) {
    final src = wallets.where(
      (w) => _isAllowedSource(w, sendingOff: sendingOff),
    );
    if (src.isEmpty) return (null, null);
    final lq = src.where((w) => w.isLiquid && (w.isDefault || w.signsLocally));
    final from = sendingOff
        ? src.where((w) => w.isSource).firstOrNull ?? src.first
        : lq.where((w) => w.isDefault).firstOrNull ??
              lq.firstOrNull ??
              src.first;
    final to = _pickToFor(from, wallets, receivingOff: receivingOff);
    if (to != null || sendingOff) return (from, to);
    for (final candidate in src) {
      if (candidate == from) continue;
      if (_pickToFor(candidate, wallets, receivingOff: receivingOff)
          case final found?) {
        return (candidate, found);
      }
    }
    return (from, null);
  }

  bool _isAllowedPair(
    SwapWallet from,
    SwapWallet to, {
    bool? sendingOff,
    bool? receivingOff,
  }) =>
      (_isAllowedSource(from, sendingOff: sendingOff) ||
          (from.isBitcoin && from.signsLocally && to.isDestination)) &&
      to.canReceiveFrom(from, receivingOff: receivingOff ?? state.receivingOff);

  Future<String?> _toReceiveAddress(SwapWallet wallet) async {
    if (wallet.destination case final d?) return d.nextReceiveAddress();
    return switch (await _getReceiveAddressUsecase.receiveAddress(
      walletId: wallet.id,
    )) {
      Ok(:final value) => value.address,
      Err() => null,
    };
  }

  SwapFailure _swapFailureFromException(Object exception) {
    if (exception is DioException) {
      return switch (exception.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout => const SwapTimeoutFailure(),
        _ => const SwapNetworkFailure(),
      };
    }
    return const SwapUnexpectedFailure();
  }

  Future<int?> getMaxAmountSat(SwapWallet fromWallet) async {
    _lastMaxFailure = null;
    try {
      if (fromWallet.isSource) return null;
      final knownBalance = fromWallet.balanceSat;
      if (knownBalance == null) return null;
      if (knownBalance <= BigInt.zero) return 0;
      final networkFee = fromWallet.isLiquid
          ? state.liquidNetworkFees!.fastest
          : state.bitcoinNetworkFees!.fastest;
      final receiveAddress = await _getReceiveAddressUsecase.receiveAddress(
        walletId: fromWallet.id,
      );
      return switch (receiveAddress) {
        Err() => null,
        Ok(:final value) => await _drainableAmountSat(
          fromWallet,
          address: value.address,
          networkFee: networkFee,
        ),
      };
    } catch (e) {
      log.severe(
        message: 'Error getting max amount sat in transfer bloc',
        error: e.runtimeType,
        trace: StackTrace.current,
      );
      return null;
    }
  }

  /// A Boltz lockup is a Taproot output, larger than the wallet's own
  /// receive output, so a max transfer to Boltz is priced against a Taproot
  /// address of the same network at the fee the lockup is built with.
  /// Otherwise the drained lockup falls a few sats short of the swap amount
  /// and [VerifyTransferLockupUsecase] rejects it.
  /// Whether [address] can receive the claim of a chain swap from
  /// [fromWallet]: the other chain, on the same network.
  Future<bool> _receivesOnDestinationChain(
    SwapWallet fromWallet,
    String address,
  ) async {
    try {
      final request = await _detectBitcoinStringUsecase.execute(
        data: address,
        environment: fromWallet.network.env,
      );
      if (request case Bip21PaymentRequest(:final network)) {
        return network.env == fromWallet.network.env &&
            (fromWallet.isLiquid
                ? network is BitcoinNetwork
                : network is LiquidNetwork);
      }
      final onDestinationChain = fromWallet.isLiquid
          ? request.isBitcoinAddress
          : request.isLiquidAddress;
      return onDestinationChain &&
          request.isTestnet != fromWallet.network.isMainnet;
    } on Exception {
      return false;
    }
  }

  Future<int?> _boltzMaxAmountSat(
    SwapWallet fromWallet, {
    required NetworkFee networkFee,
  }) async {
    return _drainableAmountSat(
      fromWallet,
      address: boltzLockupEstimateAddress(fromWallet.network),
      networkFee: networkFee,
    );
  }

  Future<int?> _drainableAmountSat(
    SwapWallet fromWallet, {
    required String address,
    required NetworkFee networkFee,
  }) async {
    _lastMaxFailure = null;
    if (fromWallet.isSource) return null;
    final knownBalance = fromWallet.balanceSat;
    if (knownBalance == null) return null;
    int absoluteFees;
    if (!fromWallet.isLiquid) {
      final preparation = await _spend.prepareBitcoin(
        walletId: fromWallet.id,
        recipients: [BitcoinTransactionRecipient.remainder(address: address)],
        networkFee: networkFee,
        selectedInputs: state.selectedUtxos
            .map((coin) => coin.outpoint)
            .toSet(),
      );

      final PreparedBitcoinSpend dummyDrainTxInfo;
      switch (preparation) {
        case Ok(:final value):
          dummyDrainTxInfo = value;
        case Err(:final failure):
          _lastMaxFailure = failure;
          return null;
      }
      absoluteFees = dummyDrainTxInfo.fee.value.toInt();

      log.info("Absolute fees: $absoluteFees");
    } else {
      if (networkFee is! RelativeFee) {
        throw BuildTransactionException('network_fees_unavailable');
      }
      final dummyResult = await _spend.prepareLiquid(
        walletId: fromWallet.id,
        address: address,
        feeRate: networkFee,
        drain: true,
      );

      final PreparedLiquidSpend dummyPset;
      switch (dummyResult) {
        case Ok(:final value):
          dummyPset = value;
        case Err(:final failure):
          _lastMaxFailure = failure;
          return null;
      }
      absoluteFees = dummyPset.fee.value.toInt();
      log.info("Absolute fees: $absoluteFees");
    }

    final selectedBalanceSat = state.selectedUtxos.fold(
      0,
      (sum, utxo) => sum + utxo.amountSat.toInt(),
    );
    final balanceSat = state.selectedUtxos.isEmpty
        ? knownBalance.toInt()
        : selectedBalanceSat;
    final maxAmountSat = balanceSat - absoluteFees;
    return maxAmountSat < 0 ? 0 : maxAmountSat;
  }

  bool _isInsufficientFundsException(Object e) {
    return e is InsufficientFundsSwapException;
  }

  Future<void> _onOrderSwapUpdated(
    TransferOrderSwapUpdated event,
    Emitter<TransferState> emit,
  ) async {
    if (event.result case Err(:final failure)) {
      emit(state.copyWith(swapFailure: failure));
      return;
    }
    final orderSwap = (event.result as Ok<OrderSwapRecord, SwapFailure>).value;
    final currentSwap = state.swap;
    if (currentSwap is! ChainSwap ||
        state.orderSwap?.localId != orderSwap.localId) {
      return;
    }
    final status = transferSwapStatusForOrderSwap(orderSwap.localStatus);
    emit(
      state.copyWith(
        orderSwap: orderSwap,
        swap: currentSwap.copyWith(
          status: status,
          sendTxid: orderSwap.localPayinTransactionId,
          receiveTxid: switch (orderSwap.outNetwork) {
            OrderSwapNetwork.bitcoin => orderSwap.order?.bitcoinTransactionId,
            OrderSwapNetwork.liquid => orderSwap.order?.liquidTransactionId,
            OrderSwapNetwork.lightning => null,
          },
        ),
      ),
    );
    _watchReceiveTransaction(state.swap);
    if (orderSwap.localStatus.isTerminal) {
      unawaited(_syncWalletAfterBroadcast(state.fromWallet!.id));
      final destinationWalletId = orderSwap.destinationWalletId;
      if (destinationWalletId != null) {
        unawaited(_syncWalletAfterBroadcast(destinationWalletId));
      }
    }
  }

  Future<void> _onBoltzSwapUpdated(
    TransferBoltzSwapUpdated event,
    Emitter<TransferState> emit,
  ) async {
    final updated = event.swap;
    final current = state.swap;
    if (updated is! ChainSwap || current == null || current.id != updated.id) {
      return;
    }
    emit(
      state.copyWith(
        swap: state.txId.isEmpty
            ? current.copyWith(status: updated.status)
            : updated,
      ),
    );
    _watchReceiveTransaction(state.swap);
    if (updated.status == SwapStatus.completed ||
        updated.status == SwapStatus.refunded) {
      unawaited(_syncWalletAfterBroadcast(updated.sendWalletId));
      final receiveWalletId = updated.receiveWalletId;
      if (updated.status == SwapStatus.completed && receiveWalletId != null) {
        unawaited(_syncWalletAfterBroadcast(receiveWalletId));
      }
      await _boltzSwapSubscription?.cancel();
      _boltzSwapSubscription = null;
    }
  }

  /// The Boltz watch stopped on a recoverable failure: the screen must not keep
  /// showing the swap as live. The mapping only reads the amount for bounds
  /// failures, which a watch never produces, so an unknown amount stays unused.
  void _onBoltzSwapWatchFailed(
    TransferBoltzSwapWatchFailed event,
    Emitter<TransferState> emit,
  ) {
    emit(
      state.copyWith(
        swapFailure: event.failure.toSwapFailure(
          amountSat: state.swap?.amountSat ?? 0,
        ),
      ),
    );
  }

  Future<void> _stopWatchingSwaps() async {
    await _orderSwapSubscription?.cancel();
    _orderSwapSubscription = null;
    await _boltzSwapSubscription?.cancel();
    _boltzSwapSubscription = null;
    await _receiveSubscription?.cancel();
    _receiveSubscription = null;
    _watchedReceiveTxId = null;
  }

  /// Observes the swap's claim or payout transaction in the receiving wallet,
  /// the only way to know it is confirmed.
  void _watchReceiveTransaction(ChainSwap? swap) {
    final walletId = swap?.receiveWalletId;
    final txId = swap?.receiveTxid;
    if (walletId == null ||
        txId == null ||
        txId.isEmpty ||
        txId == _watchedReceiveTxId) {
      return;
    }
    _watchedReceiveTxId = txId;
    _receiveSubscription?.cancel();
    _receiveSubscription = _watchSettlement
        .execute(walletId: walletId, txId: txId)
        .listen((transaction) {
          if (isClosed) return;
          add(TransferEvent.receiveTransactionUpdated(transaction));
        });
  }

  void _onReceiveTransactionUpdated(
    TransferReceiveTransactionUpdated event,
    Emitter<TransferState> emit,
  ) => emit(state.copyWith(receiveTransaction: event.transaction));

  void _watchBoltzSwap(String swapId) {
    _boltzSwapSubscription?.cancel();
    _boltzSwapSubscription = _watchSwapUsecase.execute(swapId).listen((result) {
      if (isClosed) return;
      switch (result) {
        case Ok(:final value):
          add(TransferEvent.boltzSwapUpdated(value));
        case Err(:final failure):
          // The watch is over: the bloc decides what the screen shows in the
          // event's own handler, like every other asynchronous result here.
          add(TransferEvent.boltzSwapWatchFailed(failure));
      }
    });
  }

  void _watchExchangeOrderSwap(String localId) {
    _orderSwapSubscription?.cancel();
    _orderSwapSubscription = _orders
        .watchOrder(localId)
        .listen((result) => add(TransferEvent.orderSwapUpdated(result)));
  }

  // ────── FeeModalStatePort + FeeModalActionsPort adoption ──────
  // Mirrors SendCubit's adoption. The shared modal sees an identical
  // [FeeModalSnapshot] / action surface regardless of whether it's
  // mounted by send or swap; differences in state-field naming and
  // event-vs-method dispatch all collapse here.

  static FeeModalSnapshot _modalSnapshotFromState(TransferState s) =>
      FeeModalSnapshot(
        feePresets: s.bitcoinNetworkFees,
        customFee: s.customFee,
        selectedFeeOption: s.selectedFeeOption,
        feePreviewCache: s.feePreviewCache,
        exchangeRate: s.exchangeRate,
        fiatCurrencyCode: s.fiatCurrencyCode ?? 'CAD',
        txSize: s.bitcoinTxSize ?? 140,
      );

  @override
  FeeModalSnapshot get snapshot => _modalSnapshotFromState(state);

  @override
  Stream<FeeModalSnapshot> get snapshots => stream.map(_modalSnapshotFromState);

  @override
  void requestPresetPreviews() =>
      add(const TransferEvent.presetFeesPreviewRequested());

  @override
  void requestCustomFeePreview(NetworkFee fee) =>
      add(TransferEvent.customFeePreviewRequested(fee));

  @override
  void armCustomFee(NetworkFee fee) => add(TransferEvent.customFeeArmed(fee));

  @override
  void disarmCustomFee() => add(const TransferEvent.customFeeDisarmed());

  @override
  void finalizeArmedCustomFee() =>
      add(const TransferEvent.customFeeFinalized());

  @override
  void selectFeeOption(FeeSelection selection) =>
      add(TransferEvent.feeOptionSelected(selection));
}

import 'package:swaps/order_swaps.dart';
import 'package:receive/receive.dart';

import '../../domain/usecases/get_receive_swap_limits_usecase.dart';

import 'package:primitives/primitives.dart'
    show
        LiquidNetwork,
        Network,
        BitcoinUnit,
        Err,
        NetworkCapabilities,
        NetworkCapability,
        Ok,
        Result,
        Sats;

import 'dart:async';

import 'package:swaps/swaps.dart';
import 'package:primitives/primitives.dart' show ConvertAmount, FormatAmount;
import 'package:primitives/primitives.dart'
    show AssetConstants, ConversionConstants;
import 'package:bull_pricer/bull_pricer.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:address_view/address_view.dart';
import 'package:clock/clock.dart';
import 'package:receive/src/domain/usecases/broadcast_original_transaction_usecase.dart';
import 'package:receive/src/domain/usecases/get_receive_payjoin_policy_usecase.dart';
import 'package:receive/src/domain/usecases/receive_with_payjoin_usecase.dart';
import 'package:receive/src/domain/boltz_swap_failure_to_receive_failure.dart';
import 'package:receive/src/domain/usecases/create_boltz_receive_swap_usecase.dart';
import 'package:receive/src/domain/usecases/get_receive_swap_route_usecase.dart';
import 'package:receive/src/domain/usecases/get_receive_wallets_usecase.dart';
import 'package:receive/src/domain/usecases/prepare_receive_address_usecase.dart';
import 'package:receive/src/domain/usecases/read_receive_payment_animations_usecase.dart';
import 'package:receive/src/domain/usecases/set_receive_payjoin_enabled_usecase.dart';
import 'package:receive/src/domain/usecases/watch_payjoin_usecase.dart';
import 'package:receive/src/domain/usecases/watch_receive_order_swap_usecase.dart';
import 'package:receive/src/domain/usecases/watch_receive_settlement_usecase.dart';
import 'package:receive/src/domain/usecases/watch_receive_payjoin_min_amount_usecase.dart';
import 'package:receive/src/domain/usecases/watch_receive_payjoin_enabled_usecase.dart';
import 'package:transactions/transactions.dart';
import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'receive_bloc.freezed.dart';
part 'receive_event.dart';
part 'receive_state.dart';

typedef CreateReceiveOrder =
    Future<Result<OrderSwapRecord, ReceiveFailure>> Function({
      required ReceiveWallet wallet,
      required int amountSat,
      String? note,
    });

class ReceiveBloc extends Bloc<ReceiveEvent, ReceiveState> {
  ReceiveBloc({
    required this._getReceiveWalletsUsecase,
    required this._receive,
    required this._prepareReceiveAddressUsecase,
    required this._createReceiveOrderSwapUsecase,
    required this._getReceiveSwapRouteUsecase,
    required this._createBoltzReceiveSwapUsecase,
    required this._watchSwapUsecase,
    required this._receiveWithPayjoinUsecase,
    required this._broadcastOriginalTransactionUsecase,
    required this._watchPayjoinUsecase,
    required this._transactions,
    required this._watchReceiveSettlementUsecase,
    required this._watchReceiveOrderSwapUsecase,
    required this._watchReceivePayjoinEnabledUsecase,
    required this._watchReceivePayjoinMinAmountUsecase,
    required this._getReceivePayjoinPolicyUsecase,
    required this._setReceivePayjoinEnabledUsecase,
    required this._refreshAfterLightningPayment,
    required this._resolveEntry,
    this._wallet,
    bool pollAmountQuotes = true,
    this._getReceiveSwapLimitsUsecase,
    ReadReceivePaymentAnimationsUsecase? readPaymentAnimationsUsecase,
  }) : _readPaymentAnimationsUsecase = readPaymentAnimationsUsecase,
       super(
         ReceiveState(
           showPaymentAnimations: readPaymentAnimationsUsecase == null
               ? true
               : null,
         ),
       ) {
    final readAnimations = _readPaymentAnimationsUsecase;
    if (readAnimations != null) {
      unawaited(
        readAnimations.execute().then((enabled) {
          if (!isClosed) add(ReceivePaymentAnimationsRead(enabled));
        }),
      );
    }
    on<ReceivePaymentAnimationsRead>(
      (event, emit) =>
          emit(state.copyWith(showPaymentAnimations: event.enabled)),
    );
    on<ReceiveBitcoinStarted>(_onBitcoinStarted);
    on<ReceiveLightningStarted>(_onLightningStarted);
    on<ReceiveLiquidStarted>(_onLiquidStarted);
    on<ReceiveAddressRetried>(_onAddressRetried);
    on<ReceiveAmountInputChanged>(_onAmountInputChanged);
    on<ReceiveAmountEntryChanged>(_onAmountEntryChanged);
    on<ReceiveAmountQuotesRequested>(
      _onAmountQuotesRequested,
      transformer: droppable(),
    );
    on<ReceiveAmountConfirmed>(_onAmountConfirmed);
    on<ReceiveAmountCurrencyChanged>(_onAmountCurrencyChanged);
    on<ReceiveNoteChanged>(_onNoteChanged);
    on<ReceiveNoteSaved>(_onNoteSaved);
    on<ReceiveAddressLabelAdded>(_onAddressLabelAdded);
    on<ReceiveAddressLabelRemoved>(_onAddressLabelRemoved);
    on<ReceiveNewAddressGenerated>(_onNewAddressGenerated);
    on<ReceivePayjoinUpdated>(_onPayjoinUpdated);
    on<ReceivePayjoinOriginalTxBroadcasted>(_onPayjoinOriginalTxBroadcasted);
    on<ReceivePayjoinSenderWaitElapsed>(_onPayjoinSenderWaitElapsed);
    on<ReceiveTransactionReceived>(_onReceiveTransactionReceived);
    on<ReceiveSettlementObserved>(_onSettlementObserved);
    // restartable(): a rapid on/off/on toggle must not let a stale event's
    //  in-flight session creation land after a newer event already decided
    //  the opposite outcome — restartable() drops a handler's own emit()
    //  calls once a newer ReceivePayjoinSettingChanged has started (same
    //  pattern as RecipientsBloc's search debouncing). Combined with the
    //  explicit re-check inside the handler for defense in depth.
    on<ReceivePayjoinSettingChanged>(
      _onPayjoinSettingChanged,
      // Persistence and the live watcher can report the same value. Filter
      // adjacent duplicates before restartable so either arrival order keeps
      // one handler, while enable -> disable is still preserved.
      transformer: (events, mapper) =>
          restartable<ReceivePayjoinSettingChanged>()(
            events.distinct(
              (previous, current) => previous.enabled == current.enabled,
            ),
            mapper,
          ),
    );
    on<ReceivePayjoinToggled>(_onPayjoinToggled, transformer: droppable());
    on<ReceivePayjoinMinAmountChanged>(_onPayjoinMinAmountChanged);

    // Live-react to the global payjoin setting changing anywhere in the app
    //  (e.g. the settings screen), instead of only reading it once when the
    //  bitcoin receive route is entered — otherwise a receive screen left
    //  open while the user flips the toggle in Settings never picks it up
    //  (observed live: enabling payjoin globally did nothing to an
    //  already-open receive screen).
    _payjoinSettingChangeSubscription = _watchReceivePayjoinEnabledUsecase
        .execute()
        .listen((enabled) {
          // The repository's broadcast stream outlives this bloc; never add
          //  to a closed bloc (it throws).
          if (isClosed) return;
          log.info('[ReceiveBloc] Payjoin globally enabled changed: $enabled');
          add(ReceivePayjoinSettingChanged(enabled));
        });
    _payjoinMinAmountChangeSubscription = _watchReceivePayjoinMinAmountUsecase
        .execute()
        .listen((amountSat) {
          if (isClosed) return;
          add(ReceivePayjoinMinAmountChanged(amountSat));
        });
    on<ReceiveOrderSwapUpdated>(_onOrderSwapUpdated);
    on<ReceiveLightningSwapUpdated>(_onLightningSwapUpdated);
    if (pollAmountQuotes) {
      add(const ReceiveAmountQuotesRequested());
      _amountQuoteTimer = Timer.periodic(const Duration(minutes: 1), (_) {
        if (!isClosed) add(const ReceiveAmountQuotesRequested());
      });
    }
  }

  final Receive _receive;
  final ReadReceivePaymentAnimationsUsecase? _readPaymentAnimationsUsecase;
  Timer? _amountQuoteTimer;
  final GetReceiveSwapLimitsUsecase? _getReceiveSwapLimitsUsecase;
  final GetReceiveWalletsUsecase _getReceiveWalletsUsecase;
  final PrepareReceiveAddressUsecase _prepareReceiveAddressUsecase;
  final ReceiveWithPayjoinUsecase _receiveWithPayjoinUsecase;
  final BroadcastOriginalTransactionUsecase
  _broadcastOriginalTransactionUsecase;
  final CreateReceiveOrder _createReceiveOrderSwapUsecase;
  final Future<void> Function() _refreshAfterLightningPayment;
  final Future<Result<ReceiveWallet, ReceiveFailure>> Function(ReceiveWallet)
  _resolveEntry;
  final GetReceiveSwapRouteUsecase _getReceiveSwapRouteUsecase;
  final CreateBoltzReceiveSwapUsecase _createBoltzReceiveSwapUsecase;
  final WatchSwapUsecase _watchSwapUsecase;
  final WatchPayjoinUsecase _watchPayjoinUsecase;
  final Transactions _transactions;
  final WatchReceiveSettlementUsecase _watchReceiveSettlementUsecase;
  final WatchReceiveOrderSwapUsecase _watchReceiveOrderSwapUsecase;
  final WatchReceivePayjoinEnabledUsecase _watchReceivePayjoinEnabledUsecase;
  final WatchReceivePayjoinMinAmountUsecase
  _watchReceivePayjoinMinAmountUsecase;
  final GetReceivePayjoinPolicyUsecase _getReceivePayjoinPolicyUsecase;
  final SetReceivePayjoinEnabledUsecase _setReceivePayjoinEnabledUsecase;
  final ReceiveWallet? _wallet;
  StreamSubscription<Result<PayjoinSession, ReceiveFailure>>?
  _payjoinSubscription;
  StreamSubscription<WalletTransaction>? _walletTransactionSubscription;
  StreamSubscription<WalletTransaction>? _settlementSubscription;
  int _receiveGeneration = 0;
  StreamSubscription<Result<OrderSwapRecord, ReceiveFailure>>?
  _orderSwapSubscription;
  StreamSubscription<Result<Swap, SwapsFailure>>? _lightningSwapSubscription;
  late final StreamSubscription<bool> _payjoinSettingChangeSubscription;
  late final StreamSubscription<int> _payjoinMinAmountChangeSubscription;

  Timer? _payjoinSenderWaitTimer;
  ReceiveWallet? _pendingNewAddressWallet;
  bool _newAddressInFlight = false;
  bool _noteEdited = false;

  @override
  Future<void> close() async {
    _amountQuoteTimer?.cancel();
    _payjoinSenderWaitTimer?.cancel();
    await Future.wait([
      _payjoinSubscription?.cancel() ?? Future.value(),
      _walletTransactionSubscription?.cancel() ?? Future.value(),
      _settlementSubscription?.cancel() ?? Future.value(),
      _orderSwapSubscription?.cancel() ?? Future.value(),
      _lightningSwapSubscription?.cancel() ?? Future.value(),
      _payjoinSettingChangeSubscription.cancel(),
      _payjoinMinAmountChangeSubscription.cancel(),
    ]);
    return super.close();
  }

  bool _waitForPayjoinSender(PayjoinReceiverSession? payjoin) {
    _payjoinSenderWaitTimer?.cancel();
    _payjoinSenderWaitTimer = null;
    final until = payjoin?.fallbackAvailableAt;
    if (payjoin == null || !payjoin.isOngoing || until == null) return false;
    final remaining = until.difference(clock.now());
    if (remaining <= Duration.zero) return false;
    _payjoinSenderWaitTimer = Timer(remaining, () {
      if (!isClosed) add(ReceivePayjoinSenderWaitElapsed(payjoin.id));
    });
    return true;
  }

  ReceiveState _withoutPayjoin() {
    _payjoinSenderWaitTimer?.cancel();
    _payjoinSenderWaitTimer = null;
    return state.copyWith(payjoin: null, isWaitingForPayjoinSender: false);
  }

  /// Whether a payjoin receiver session should exist for [wallet] right now:
  /// it must be able to sign locally (payjoin needs to sign a proposal
  /// non-interactively), the global setting must be on, AND the wallet must
  /// have a balance — a payjoin proposal needs at least one UTXO to
  /// contribute as an input.
  ///
  /// Unconfirmed counts, on purpose: the contribution path draws from BDK's
  /// listUnspent (which includes unconfirmed outputs) and an unconfirmed
  /// output is spendable, so gating on confirmations would leave the app
  /// contradicting itself for as long as a confirmation takes — a balance on
  /// screen next to "no balance yet to contribute".
  ///
  /// KNOWN ACCEPTED LIMITATION. A payjoin transaction spending one of our
  /// unconfirmed inputs dies if that input's parent is replaced (BIP125) after
  /// both sides consider the payment done: the sender keeps their funds, and
  /// nothing here re-broadcasts the original fallback — _watchForFallback
  /// watches for the original APPEARING, not for the payjoin DISAPPEARING.
  /// _filterAvailableUtxos lowers the probability (confirmed candidates are
  /// preferred whenever one covers the payment) but does not close the
  /// scenario; the mitigation that would is a watcher re-broadcasting the
  /// original when an observed payjoin transaction never confirms, which
  /// belongs to the deferred watch-for-broadcast work.
  bool _isPayjoinEligible(ReceiveWallet wallet, bool payjoinEnabled) =>
      NetworkCapabilities.supports(wallet.network, NetworkCapability.payjoin) &&
      wallet.signsLocally &&
      payjoinEnabled &&
      (wallet.balanceSat?.isNegative == false &&
          wallet.balanceSat != BigInt.zero);

  Future<void> _onAddressRetried(
    ReceiveAddressRetried event,
    Emitter<ReceiveState> emit,
  ) async {
    if (state.qrData.isNotEmpty || state.failure == null) return;

    // An address lookup failure does not revoke the existing wallet's
    // admission. Keep accepting live edits while checking that same wallet.
    final wallet = state.wallet;
    final retryWallet =
        wallet != null &&
            state.walletAdmitted &&
            state.admissionFailure == null &&
            state.failure is ReceiveAddressUnavailableFailure
        ? (wallet.id, wallet.network)
        : null;
    switch (state.type) {
      case ReceiveType.bitcoin:
        await _startBitcoin(wallet, emit, retryWallet: retryWallet);
      case ReceiveType.liquid:
        await _startLiquid(emit, retryWallet: retryWallet);
      case ReceiveType.lightning:
      case null:
        break;
    }
  }

  ReceiveState _clearOnChainDraft(ReceiveState current) {
    _noteEdited = false;
    return current.copyWith(
      inputAmount: '',
      amountConversion: null,
      confirmedConversion: null,
      amountEntryValid: true,
      confirmedAmountSat: null,
      note: '',
      confirmedNote: '',
      addressLabels: const [],
    );
  }

  Future<void> _onBitcoinStarted(
    ReceiveBitcoinStarted event,
    Emitter<ReceiveState> emit,
  ) => _startBitcoin(event.wallet, emit);

  Future<void> _startBitcoin(
    ReceiveWallet? requestedWallet,
    Emitter<ReceiveState> emit, {
    (String, Network)? retryWallet,
  }) async {
    final pending = _pendingNewAddressWallet;
    if (pending != null &&
        pending.isBitcoin &&
        (requestedWallet == null || requestedWallet.id == pending.id)) {
      await _onNewAddressGenerated(const ReceiveNewAddressGenerated(), emit);
      return;
    }
    final generation = _invalidateTransactionObservation();
    emit(
      state.copyWith(
        tx: null,
        creatingSwap: false,
        revealedAddressGeneration: null,
        walletAdmitted: retryWallet != null,
        admissionFailure: null,
      ),
    );
    _pendingNewAddressWallet = null;
    final isWalletChange =
        requestedWallet != null && state.wallet?.id != requestedWallet.id;
    if (isWalletChange) {
      // Clear the previous wallet's payjoin receiver and stop watching it
      // so the URI does not embed a payjoin link from the old wallet.
      await _payjoinSubscription?.cancel();
      if (generation != _receiveGeneration || emit.isDone) return;
      emit(_withoutPayjoin().copyWith(payjoinAttemptSettled: false));
    }

    final eventWallet = requestedWallet != null && requestedWallet.isBitcoin
        ? requestedWallet
        : null;
    final currentWallet = state.wallet;
    if (currentWallet != null && !currentWallet.isBitcoin) {
      emit(state.copyWith(wallet: null, bitcoinAddress: null));
    } else {
      emit(state.copyWith(wallet: eventWallet, bitcoinAddress: null));
    }

    // Start presenting Bitcoin while the address is loading. Only an
    // address retry for the admitted wallet keeps the draft.
    emit(
      (retryWallet == null ? _clearOnChainDraft(state) : state).copyWith(
        type: ReceiveType.bitcoin,
        failure: null,
        // The eligibility decision for this address starts here and is only
        // settled after the block below. Until then the QR must wait.
        payjoinAttemptSettled: false,
      ),
    );

    final walletsResult = await _getReceiveWalletsUsecase.execute(
      onlyBitcoin: true,
    );
    if (generation != _receiveGeneration || emit.isDone) return;
    final candidate =
        eventWallet ?? (_wallet?.isBitcoin == true ? _wallet : null);
    final admitted = await _admitEntry(candidate);
    if (generation != _receiveGeneration || emit.isDone) return;
    if (admitted case Err(:final failure)) {
      emit(
        state.copyWith(wallet: null, walletAdmitted: false, failure: failure),
      );
      return;
    }
    final ReceiveWallet wallet;
    switch (GetReceiveWalletsUsecase.selectBitcoin(
      catalog: walletsResult,
      explicitWallet: (admitted as Ok<ReceiveWallet?, ReceiveFailure>).value,
      currentWallet: state.wallet,
    )) {
      case Ok(:final value):
        wallet = value.wallet;
        emit(
          (retryWallet != null && (wallet.id, wallet.network) != retryWallet
                  ? _clearOnChainDraft(state)
                  : state)
              .copyWith(
                wallet: wallet,
                wallets: value.choices,
                walletAdmitted: true,
              ),
        );
      case Err(:final failure):
        emit(
          state.copyWith(
            failure: failure,
            payjoinAttemptSettled: true,
            walletAdmitted: false,
          ),
        );
        return;
    }

    if (state.bitcoinUnit == null) {
      // If the bitcoin unit is not set yet, we need to get it from the settings
      // And set the input amount currency code to the bitcoin unit code
      // if no other currency code was selected yet.
      final settingsResult = await _receive.settings();
      if (generation != _receiveGeneration || emit.isDone) return;
      switch (settingsResult) {
        case Ok(:final value):
          emit(
            state.copyWith(
              bitcoinUnit: value.bitcoinUnit,
              inputAmountCurrencyCode: state.inputAmountCurrencyCode.isNotEmpty
                  ? state.inputAmountCurrencyCode
                  : value.bitcoinUnit.code,
            ),
          );
        case Err(:final failure):
          emit(state.copyWith(failure: failure, payjoinAttemptSettled: true));
          return;
      }
    }

    if (state.fiatCurrencyCode.isEmpty) {
      // If the fiat currency code is not set yet, we need to get it from the settings
      final settingsResult = await _receive.settings();
      if (generation != _receiveGeneration || emit.isDone) return;
      switch (settingsResult) {
        case Ok(:final value):
          emit(state.copyWith(fiatCurrencyCode: value.currencyCode));
        case Err(:final failure):
          emit(state.copyWith(failure: failure, payjoinAttemptSettled: true));
          return;
      }
    }

    if (state.fiatCurrencyCodes.isEmpty) {
      emit(state.copyWith(fiatCurrencyCodes: SupportedCurrency.codes));
    }

    var bitcoinAddress = state.bitcoinAddress;
    if (bitcoinAddress == null) {
      // If the bitcoin address is not set yet, we need to get it from the wallet
      final addressResult = await _prepareReceiveAddressUsecase.execute(
        walletId: wallet.id,
      );
      if (generation != _receiveGeneration || emit.isDone) return;
      switch (addressResult) {
        case Ok(:final value):
          bitcoinAddress = value;
          emit(
            state.copyWith(
              bitcoinAddress: value,
              revealedAddressGeneration: generation,
            ),
          );
          final note = await _loadAddressLabel(bitcoinAddress.address);
          final labels = await _loadAddressLabels(bitcoinAddress.address);
          if (generation != _receiveGeneration || emit.isDone) return;
          emit(state.copyWith(addressLabels: labels));
          if (!_noteEdited) emit(state.copyWith(note: note));
        case Err(:final failure):
          emit(state.copyWith(failure: failure, payjoinAttemptSettled: true));
          return;
      }
    }

    // If the payjoin receiver is not set yet, we need to create it, but only
    //  if the wallet is eligible (see _isPayjoinEligible: not watch-only,
    //  payjoin enabled globally, and a balance to contribute) —
    //  when disabled the QR must never advertise a pj= endpoint, or the
    //  sender's wallet would attempt a payjoin nobody here will process.
    //
    // Fails closed (disabled) rather than propagating: an unreadable
    //  setting must not leave payjoinGloballyEnabled null, and must not
    //  abort the receive — the address itself is fine, it just cannot
    //  advertise a pj= endpoint.
    final bool payjoinEnabled;
    final int? payjoinMinAmountSat;
    final policyResult = await _getReceivePayjoinPolicyUsecase.execute();
    if (generation != _receiveGeneration || emit.isDone) return;
    switch (policyResult) {
      case Ok(:final value):
        payjoinEnabled = value.enabled;
        payjoinMinAmountSat = value.minimumAmountSat;
      case Err():
        // Logged by the use-case; fail closed.
        payjoinEnabled = false;
        payjoinMinAmountSat = null;
    }
    // The state must know the setting: ReceiveState.isPayjoinLoading (and
    // through it the QR's paymentRequest) waits for a payjoin session
    // unless it can see payjoin is disabled. payjoinMinAmountSat is carried
    // too so the in-progress screen can explain a below-minimum decline.
    emit(
      state.copyWith(
        payjoinGloballyEnabled: payjoinEnabled,
        payjoinMinAmountSat: payjoinMinAmountSat,
      ),
    );
    if (state.payjoin == null && _isPayjoinEligible(wallet, payjoinEnabled)) {
      PayjoinReceiverSession? payjoin;
      final result = await _receiveWithPayjoinUsecase.execute(
        walletId: wallet.id,
        network: wallet.bitcoinNetwork,
        address: bitcoinAddress.address,
      );
      if (generation != _receiveGeneration || emit.isDone) return;
      switch (result) {
        case Ok(:final value):
          // Same belt-and-suspenders re-check as _onPayjoinSettingChanged:
          //  the setting could have been toggled off while the directory
          //  round trip above was in flight — never arm a watcher and
          //  surface a pj= QR that the (already-updated) chip says is
          //  disabled.
          if (state.payjoinGloballyEnabled == payjoinEnabled) {
            payjoin = value;
            _watchPayjoin(payjoin);
          }
        case Err():
          // Logged by the use-case, not stored: nothing renders a payjoin
          //  creation failure. The receive itself is unaffected — the address
          //  just cannot advertise a pj= endpoint — so the only state that
          //  matters is that the attempt is over, carried by
          //  payjoinAttemptSettled.
          break;
      }

      emit(
        state.copyWith(
          payjoin: payjoin,
          isWaitingForPayjoinSender: _waitForPayjoinSender(payjoin),
        ),
      );
    } else if (state.payjoin != null &&
        !_isPayjoinEligible(wallet, payjoinEnabled)) {
      // If the wallet is watch only, payjoin was turned off since we last
      //  created a receiver, or the wallet no longer has a balance to
      //  contribute, clear it.
      emit(_withoutPayjoin());
      // cancel the payjoin subscription as well if it exists
      await _payjoinSubscription?.cancel();
      if (generation != _receiveGeneration || emit.isDone) return;
    }

    // Settled on EVERY path above — created, failed, cleared, or never
    //  attempted because the wallet was ineligible. Unconditional on
    //  purpose: this is the single place the QR is released, so a branch
    //  added above cannot forget to release it and hang the screen.
    emit(state.copyWith(payjoinAttemptSettled: true));

    // Start watching for transactions on the wallet address
    _watchWalletTransactionToAddress(
      walletId: wallet.id,
      address: bitcoinAddress.address,
    );

    if (state.exchangeRate == null) {
      // If the exchange rate is not set yet, we need to get it from the settings
      final priceResult = await _receive.convertAmount();
      if (generation != _receiveGeneration || emit.isDone) return;
      switch (priceResult) {
        case Ok(:final value):
          emit(state.copyWith(exchangeRate: value));
        // Receiving works without a price: no fiat value is shown.
        case Err(failure: ReceivePriceUnavailableFailure()):
          break;
        case Err(:final failure):
          emit(state.copyWith(failure: failure));
          return;
      }
    }
  }

  Future<void> _onLightningStarted(
    ReceiveLightningStarted event,
    Emitter<ReceiveState> emit,
  ) async {
    final generation = _invalidateTransactionObservation();
    emit(
      state.copyWith(
        tx: null,
        creatingSwap: false,
        revealedAddressGeneration: null,
        walletAdmitted: false,
        admissionFailure: null,
      ),
    );
    _pendingNewAddressWallet = null;
    // Emit a state with the Lightning type so the UI can update allready before
    // the async data is loaded. Remove values that should
    // not be shared between the different receive types. Currently only the
    // amount and note shouldn't be shared. But for Lightning, also clear the
    // swap since it goes to the amount screen first and so a new swap should
    // be created anyways.
    emit(
      state.copyWith(
        type: ReceiveType.lightning,
        swapRoute: null,
        swapLimits: null,
        lightningSwap: null,
        orderSwap: null,
        inputAmount: '',
        amountConversion: null,
        confirmedConversion: null,
        amountEntryValid: true,
        confirmedAmountSat: null,
        note: '',
        confirmedNote: '',
        addressLabels: const [],
        failure: null,
      ),
    );

    {
      // Admission is checked on every entry, including restored routes.
      final settingsResult = await _receive.settings(
        mode: ReceiveNetworkType.lightning,
        selectedNetwork: (state.wallet ?? _wallet)?.network,
      );
      if (generation != _receiveGeneration || emit.isDone) return;
      switch (settingsResult) {
        case Ok(:final value):
          emit(
            state.copyWith(
              bitcoinUnit: value.bitcoinUnit,
              inputAmountCurrencyCode: state.inputAmountCurrencyCode.isNotEmpty
                  ? state.inputAmountCurrencyCode
                  : value.bitcoinUnit.code,
            ),
          );
        case Err(:final failure):
          emit(state.copyWith(admissionFailure: failure, failure: failure));
          return;
      }
    }

    if (state.fiatCurrencyCode.isEmpty) {
      // If the fiat currency code is not set yet, we need to get it from the settings
      final settingsResult = await _receive.settings();
      if (generation != _receiveGeneration || emit.isDone) return;
      switch (settingsResult) {
        case Ok(:final value):
          emit(state.copyWith(fiatCurrencyCode: value.currencyCode));
        case Err(:final failure):
          emit(state.copyWith(failure: failure));
          return;
      }
    }

    if (state.fiatCurrencyCodes.isEmpty) {
      emit(state.copyWith(fiatCurrencyCodes: SupportedCurrency.codes));
    }

    // If no wallet is passed through the constructor, get the default liquid wallet,
    //  which is the default wallet to receive lightning payments since fees are lower
    //  than on the bitcoin network.
    final admitted = await _admitEntry(_wallet);
    if (generation != _receiveGeneration || emit.isDone) return;
    if (admitted case Err(:final failure)) {
      emit(
        state.copyWith(wallet: null, walletAdmitted: false, failure: failure),
      );
      return;
    }
    final presetWallet = (admitted as Ok<ReceiveWallet?, ReceiveFailure>).value;
    ReceiveWallet? wallet = presetWallet?.isLiquid == true
        ? presetWallet
        : null;
    if (presetWallet != null &&
        presetWallet.isBitcoin &&
        (await _getReceiveSwapRouteUsecase.execute()).startsWithBoltz) {
      wallet = presetWallet;
    }
    if (wallet == null) {
      final walletsResult = await _getReceiveWalletsUsecase.execute(
        onlyLiquid: true,
        onlyDefaults: true,
      );
      if (generation != _receiveGeneration || emit.isDone) return;
      switch (walletsResult) {
        case Ok(:final value):
          // .first throws on an empty list, and an empty list is a
          //  legitimate Ok from the use-case rather than a thrown failure.
          if (value.isEmpty) {
            log.warning('No liquid wallet available to receive into');
            emit(
              state.copyWith(failure: const ReceiveAddressUnavailableFailure()),
            );
            return;
          }
          wallet = value.first;
        case Err(:final failure):
          emit(state.copyWith(failure: failure));
          return;
      }
    }
    final route = await _getReceiveSwapRouteUsecase.execute();
    if (generation != _receiveGeneration || emit.isDone) return;
    emit(state.copyWith(wallet: wallet, swapRoute: route, swapLimits: null));
    final getLimits = _getReceiveSwapLimitsUsecase;
    if (state.lightningLimits.requiresBounds && getLimits != null) {
      switch (await getLimits.execute(isLiquid: wallet.isLiquid)) {
        case Ok(:final value):
          if (generation != _receiveGeneration || emit.isDone) return;
          emit(state.copyWith(swapLimits: value));
        case Err(:final failure):
          if (generation != _receiveGeneration || emit.isDone) return;
          emit(state.copyWith(failure: failure));
          return;
      }
    }
    emit(state.copyWith(wallet: wallet, walletAdmitted: true));

    if (state.exchangeRate == null) {
      // If the exchange rate is not set yet, we need to get it from the settings
      final priceResult = await _receive.convertAmount();
      if (generation != _receiveGeneration || emit.isDone) return;
      switch (priceResult) {
        case Ok(:final value):
          emit(state.copyWith(exchangeRate: value));
        // Receiving works without a price: no fiat value is shown.
        case Err(failure: ReceivePriceUnavailableFailure()):
          break;
        case Err(:final failure):
          emit(state.copyWith(failure: failure));
          return;
      }
    }
  }

  Future<void> _onLiquidStarted(
    ReceiveLiquidStarted event,
    Emitter<ReceiveState> emit,
  ) => _startLiquid(emit);

  Future<void> _startLiquid(
    Emitter<ReceiveState> emit, {
    (String, Network)? retryWallet,
  }) async {
    final pending = _pendingNewAddressWallet;
    if (pending != null && pending.isLiquid) {
      await _onNewAddressGenerated(const ReceiveNewAddressGenerated(), emit);
      return;
    }
    final generation = _invalidateTransactionObservation();
    emit(
      state.copyWith(
        tx: null,
        creatingSwap: false,
        revealedAddressGeneration: null,
        walletAdmitted: retryWallet != null,
        admissionFailure: null,
      ),
    );
    _pendingNewAddressWallet = null;
    emit(
      (retryWallet == null ? _clearOnChainDraft(state) : state).copyWith(
        type: ReceiveType.liquid,
        failure: null,
      ),
    );

    {
      // Admission is checked on every entry, including restored routes.
      final settingsResult = await _receive.settings(
        mode: ReceiveNetworkType.liquid,
        selectedNetwork: (state.wallet ?? _wallet)?.network,
      );
      if (generation != _receiveGeneration || emit.isDone) return;
      switch (settingsResult) {
        case Ok(:final value):
          emit(
            state.copyWith(
              bitcoinUnit: value.bitcoinUnit,
              inputAmountCurrencyCode: state.inputAmountCurrencyCode.isNotEmpty
                  ? state.inputAmountCurrencyCode
                  : value.bitcoinUnit.code,
            ),
          );
        case Err(:final failure):
          emit(
            state.copyWith(
              admissionFailure: failure,
              failure: failure,
              walletAdmitted: false,
            ),
          );
          return;
      }
    }

    if (state.fiatCurrencyCode.isEmpty) {
      // If the fiat currency code is not set yet, we need to get it from the settings
      final settingsResult = await _receive.settings();
      if (generation != _receiveGeneration || emit.isDone) return;
      switch (settingsResult) {
        case Ok(:final value):
          emit(state.copyWith(fiatCurrencyCode: value.currencyCode));
        case Err(:final failure):
          emit(state.copyWith(failure: failure, walletAdmitted: false));
          return;
      }
    }

    if (state.fiatCurrencyCodes.isEmpty) {
      emit(state.copyWith(fiatCurrencyCodes: SupportedCurrency.codes));
    }

    // If no liquid wallet is passed through the constructor, get the
    // default liquid wallet (same network guard as the bitcoin flow: the
    // preselected wallet survives tab switches).
    final admitted = await _admitEntry(
      _wallet?.isLiquid == true ? _wallet : null,
    );
    if (generation != _receiveGeneration || emit.isDone) return;
    if (admitted case Err(:final failure)) {
      emit(
        state.copyWith(wallet: null, walletAdmitted: false, failure: failure),
      );
      return;
    }
    ReceiveWallet? wallet =
        (admitted as Ok<ReceiveWallet?, ReceiveFailure>).value;
    if (wallet == null) {
      final walletsResult = await _getReceiveWalletsUsecase.execute(
        onlyLiquid: true,
        onlyDefaults: true,
      );
      if (generation != _receiveGeneration || emit.isDone) return;
      switch (walletsResult) {
        case Ok(:final value):
          // .first throws on an empty list, and an empty list is a
          //  legitimate Ok from the use-case rather than a thrown failure.
          if (value.isEmpty) {
            log.warning('No liquid wallet available to receive into');
            emit(
              state.copyWith(
                failure: const ReceiveAddressUnavailableFailure(),
                walletAdmitted: false,
              ),
            );
            return;
          }
          wallet = value.first;
        case Err(:final failure):
          emit(state.copyWith(failure: failure, walletAdmitted: false));
          return;
      }
    }
    emit(
      (retryWallet != null && (wallet.id, wallet.network) != retryWallet
              ? _clearOnChainDraft(state)
              : state)
          .copyWith(
            wallet: wallet,
            walletAdmitted: true,
            liquidAddress:
                state.liquidAddress?.walletId == wallet.id &&
                    state.wallet?.network == wallet.network
                ? state.liquidAddress
                : null,
          ),
    );

    var liquidAddress = state.liquidAddress;
    if (liquidAddress == null) {
      // If the liquid address is not set yet, we need to get it from the wallet
      final addressResult = await _prepareReceiveAddressUsecase.execute(
        walletId: wallet.id,
      );
      if (generation != _receiveGeneration || emit.isDone) return;
      switch (addressResult) {
        case Ok(:final value):
          liquidAddress = value;
          emit(
            state.copyWith(
              liquidAddress: value,
              revealedAddressGeneration: generation,
            ),
          );
          final note = await _loadAddressLabel(liquidAddress.address);
          final labels = await _loadAddressLabels(liquidAddress.address);
          if (generation != _receiveGeneration || emit.isDone) return;
          emit(state.copyWith(addressLabels: labels));
          if (!_noteEdited) emit(state.copyWith(note: note));
        case Err(:final failure):
          emit(state.copyWith(failure: failure));
          return;
      }
    }

    // A retained address carries the earlier successful reveal outcome.
    emit(state.copyWith(revealedAddressGeneration: generation));

    // Start watching for transactions on the wallet address
    _watchWalletTransactionToAddress(
      walletId: wallet.id,
      address: liquidAddress.address,
    );

    if (state.exchangeRate == null) {
      // If the exchange rate is not set yet, we need to get it from the settings
      final priceResult = await _receive.convertAmount();
      if (generation != _receiveGeneration || emit.isDone) return;
      switch (priceResult) {
        case Ok(:final value):
          emit(state.copyWith(exchangeRate: value));
        // Receiving works without a price: no fiat value is shown.
        case Err(failure: ReceivePriceUnavailableFailure()):
          break;
        case Err(:final failure):
          emit(state.copyWith(failure: failure));
          return;
      }
    }
  }

  Future<void> _onAmountQuotesRequested(
    ReceiveAmountQuotesRequested event,
    Emitter<ReceiveState> emit,
  ) async {
    if (state.creatingSwap) return;
    final result = await _receive.amountQuotes();
    if (emit.isDone) return;
    switch (result) {
      case Ok(:final value):
        emit(state.copyWith(amountQuotes: value));
      case Err():
        emit(state.copyWith(amountQuotes: const {}));
    }
  }

  void _onAmountEntryChanged(
    ReceiveAmountEntryChanged event,
    Emitter<ReceiveState> emit,
  ) {
    if (state.creatingSwap ||
        !state.walletAdmitted ||
        state.admissionFailure != null) {
      return;
    }
    // The address failure keeps Retry visible while this draft is edited.
    final addressFailure = state.failure is ReceiveAddressUnavailableFailure
        ? state.failure
        : null;
    final amountFailure = ReceiveAmountConversion.validateQuantity(event.sats);
    if (amountFailure != null) {
      emit(
        state.copyWith(
          amountEntryValid: false,
          failure: addressFailure ?? amountFailure,
        ),
      );
      return;
    }
    final conversion = event.isEdit
        ? ReceiveAmountConversion.fromEdit(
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
        inputAmountCurrencyCode: event.isEdit
            ? BitcoinUnit.sats.code
            : state.inputAmountCurrencyCode,
        inputAmount: event.isEdit
            ? event.sats?.toString() ?? ''
            : state.inputAmount,
        failure: event.isEdit ? addressFailure : state.failure,
      ),
    );
  }

  Future<void> _onAmountInputChanged(
    ReceiveAmountInputChanged event,
    Emitter<ReceiveState> emit,
  ) async {
    if (state.admissionFailure != null) return;
    String amount;
    ReceiveFailure? amountFailure;

    if (event.amount.isEmpty) {
      amount = event.amount;
      amountFailure = null;
    } else if (state.isInputAmountFiat) {
      final amountFiat = double.tryParse(event.amount);
      final isDecimalPoint = event.amount == '.';
      amount = amountFiat == null && !isDecimalPoint
          ? state.inputAmount
          : event.amount;
    } else if (state.inputAmountCurrencyCode == BitcoinUnit.sats.code) {
      // If the amount is in sats, make sure it is a valid BigInt and do not
      //  allow a decimal point or for it to be bigger than the max sats amount that can exist.
      final amountSats = BigInt.tryParse(event.amount);
      final hasDecimals = event.amount.contains('.');
      if (amountSats == null || hasDecimals) {
        amount = state.inputAmount; // revert if not integer
      } else {
        amount = amountSats.toString();
      }
    } else {
      // If the amount is in BTC, make sure it is a valid double and
      //  do not allow more than 8 decimal places and that it is not bigger than the max bitcoin amount that can exist.
      final amountBtc = double.tryParse(event.amount);
      final decimals = event.amount.split('.').last.length;
      final isDecimalPoint = event.amount == '.';
      if ((amountBtc == null && !isDecimalPoint) ||
          decimals > BitcoinUnit.btc.decimals) {
        amount = state.inputAmount;
      } else {
        amount = event.amount;
      }
    }

    int inputSat = 0;
    if (amount.isNotEmpty) {
      if (state.isInputAmountFiat) {
        // A long enough digit string parses to double.infinity, and
        //  fiatToSats would then reach (infinity * 1e8).round(), which throws
        //  UnsupportedError. There is no try/catch above this any more, so
        //  the non-finite case is rejected as an out-of-bounds amount — which
        //  is what it is — instead of being converted.
        final amountFiat = double.tryParse(amount) ?? 0;
        if (!amountFiat.isFinite) {
          emit(
            state.copyWith(
              inputAmount: state.inputAmount,
              failure: ReceiveAmountAboveProtocolLimitFailure(
                limitAmountSat: ConversionConstants.maxSatsAmount.toInt(),
              ),
            ),
          );
          return;
        }
        // A fiat amount is only offered with a price.
        final rate = state.exchangeRate;
        inputSat = rate == null
            ? 0
            : ConvertAmount.fiatToSats(amountFiat, rate);
      } else if (state.inputAmountCurrencyCode == BitcoinUnit.sats.code) {
        inputSat = int.tryParse(amount) ?? 0;
      } else {
        inputSat = ConvertAmount.btcToSats(double.tryParse(amount) ?? 0);
      }
    }
    if (inputSat > ConversionConstants.maxSatsAmount.toInt()) {
      amountFailure = ReceiveAmountAboveProtocolLimitFailure(
        limitAmountSat: ConversionConstants.maxSatsAmount.toInt(),
      );
      amount = state.inputAmount;
    }

    // A validation pass clears any previous failure (including a failed
    // swap creation) so the user can retry with the corrected amount.
    emit(state.copyWith(inputAmount: amount, failure: amountFailure));
  }

  Future<void> _onAmountCurrencyChanged(
    ReceiveAmountCurrencyChanged event,
    Emitter<ReceiveState> emit,
  ) async {
    if (state.admissionFailure != null) return;
    double? exchangeRate = state.exchangeRate;
    String fiatCurrencyCode = state.fiatCurrencyCode;

    if (![
      BitcoinUnit.btc.code,
      BitcoinUnit.sats.code,
    ].contains(event.currencyCode)) {
      // If the currency is a fiat currency, retrieve the exchange rate and replace
      //  the current exchange rate and fiat currency code.
      fiatCurrencyCode = event.currencyCode;
      switch (await _receive.convertAmount(currencyCode: event.currencyCode)) {
        case Ok(:final value):
          exchangeRate = value;
        // No price for that currency: stay on the current one, or a fiat
        // amount would request zero sats.
        case Err(failure: ReceivePriceUnavailableFailure()):
          return;
        case Err(:final failure):
          emit(state.copyWith(failure: failure));
          return;
      }
    } else {
      // If the currency is a bitcoin unit, set the fiat currency and exchange
      //  rate back to the currency from the settings.
      switch (await _receive.settings()) {
        case Ok(:final value):
          fiatCurrencyCode = value.currencyCode;
        case Err(:final failure):
          emit(state.copyWith(failure: failure));
          return;
      }
      switch (await _receive.convertAmount()) {
        case Ok(:final value):
          exchangeRate = value;
        // Bitcoin units work without a price: no fiat value is shown.
        case Err(failure: ReceivePriceUnavailableFailure()):
          exchangeRate = null;
        case Err(:final failure):
          emit(state.copyWith(failure: failure));
          return;
      }
    }

    emit(
      state.copyWith(
        inputAmountCurrencyCode: event.currencyCode,
        fiatCurrencyCode: fiatCurrencyCode,
        exchangeRate: exchangeRate,
        inputAmount: '',
        failure: null,
      ),
    );
  }

  Future<void> _onAmountConfirmed(
    ReceiveAmountConfirmed event,
    Emitter<ReceiveState> emit,
  ) async {
    final generation = _receiveGeneration;
    if (state.creatingSwap) return;
    final wallet = state.wallet;
    if (!state.canConfirmAmount || wallet == null) {
      emit(
        state.copyWith(
          failure:
              state.admissionFailure ??
              const ReceiveAddressUnavailableFailure(),
        ),
      );
      return;
    }
    final quantity = state.inputAmountCurrencyCode == BitcoinUnit.sats.code
        ? BigInt.tryParse(state.inputAmount)
        : BigInt.from(state.inputAmountSat);
    final amountFailure = ReceiveAmountConversion.validateQuantity(quantity);
    if (amountFailure != null) {
      emit(state.copyWith(amountEntryValid: false, failure: amountFailure));
      return;
    }
    final confirmedAmountSat = state.inputAmountSat;
    final conversion = state.amountConversion;
    final note = state.note;

    if (state.type != ReceiveType.lightning) {
      // No further checks on the amount are needed for normal
      // bitcoin and liquid transactions, they don't have receive limits.
      emit(
        state.copyWith(
          confirmedConversion: conversion,
          confirmedAmountSat: confirmedAmountSat > 0
              ? confirmedAmountSat
              : null,
        ),
      );
      return;
    }
    if (state.lightningLimits.requiresBounds && !state.canCreateInvoice) return;
    emit(
      state.copyWith(
        creatingSwap: true,
        lightningSwap: null,
        orderSwap: null,
        failure: null,
      ),
    );
    await _stopWatchingLightningSwaps();
    if (await _receiveLightningViaBoltz(
      wallet: wallet,
      amountSat: confirmedAmountSat,
      conversion: conversion,
      note: note,
      generation: generation,
      emit: emit,
    )) {
      return;
    }
    final result = await _createReceiveOrderSwapUsecase(
      wallet: wallet,
      amountSat: confirmedAmountSat,
      note: note,
    );
    if (generation != _receiveGeneration || emit.isDone) return;
    switch (result) {
      case Ok(:final value):
        _watchOrderSwap(value.localId);
        _watchWalletTransactionToAddress(
          walletId: wallet.id,
          address: value.destination,
        );
        emit(
          state.copyWith(
            confirmedAmountSat: confirmedAmountSat,
            confirmedConversion: conversion,
            confirmedNote: note,
            orderSwap: value,
            creatingSwap: false,
          ),
        );
      case Err(:final failure):
        emit(state.copyWith(creatingSwap: false, failure: failure));
    }
  }

  Future<void> _onNoteChanged(
    ReceiveNoteChanged event,
    Emitter<ReceiveState> emit,
  ) async {
    // The Advanced settings field dispatches only values accepted by the shared
    // NoteValidator. The UI translates its typed violations; the bloc preserves
    // the last valid draft and the existing trim-on-save behavior.
    // An explicit clear is also a draft edit and must beat label hydration.
    _noteEdited = true;
    emit(state.copyWith(note: event.note.trim()));
  }

  Future<void> _onNoteSaved(
    ReceiveNoteSaved event,
    Emitter<ReceiveState> emit,
  ) async {
    final address = switch (state.type) {
      ReceiveType.bitcoin => state.bitcoinAddress,
      ReceiveType.liquid => state.liquidAddress,
      _ => null,
    };
    if (address == null) return;

    final result = await _receive.saveAddressNote(
      address: address.address,
      walletId: address.walletId,
      note: state.note,
    );
    if (result case Err(:final failure)) {
      emit(state.copyWith(failure: failure));
    }
  }

  WalletAddress? get _shownOnChainAddress => switch (state.type) {
    ReceiveType.bitcoin => state.bitcoinAddress,
    ReceiveType.liquid => state.liquidAddress,
    _ => null,
  };

  Future<void> _onAddressLabelAdded(
    ReceiveAddressLabelAdded event,
    Emitter<ReceiveState> emit,
  ) async {
    final address = _shownOnChainAddress;
    if (address == null) return event.onDone(false);
    final result = await _receive.addAddressLabel(
      address: address.address,
      walletId: address.walletId,
      label: event.label,
    );
    await _afterLabelChange(address, result, event.onDone, emit);
  }

  Future<void> _onAddressLabelRemoved(
    ReceiveAddressLabelRemoved event,
    Emitter<ReceiveState> emit,
  ) async {
    final address = _shownOnChainAddress;
    if (address == null) return event.onDone(false);
    final result = await _receive.removeAddressLabel(
      address: address.address,
      label: event.label,
    );
    await _afterLabelChange(address, result, event.onDone, emit);
  }

  Future<void> _afterLabelChange(
    WalletAddress address,
    Result<void, ReceiveFailure> result,
    void Function(bool) onDone,
    Emitter<ReceiveState> emit,
  ) async {
    final kept = result is Ok;
    if (kept) {
      final labels = await _loadAddressLabels(address.address);
      if (!emit.isDone && _shownOnChainAddress?.address == address.address) {
        emit(state.copyWith(addressLabels: labels));
      }
    }
    onDone(kept);
  }

  Future<void> _onNewAddressGenerated(
    ReceiveNewAddressGenerated event,
    Emitter<ReceiveState> emit,
  ) async {
    if (_newAddressInFlight) return;
    _newAddressInFlight = true;
    try {
      await _generateNewAddress(emit);
    } finally {
      _newAddressInFlight = false;
    }
  }

  Future<void> _generateNewAddress(Emitter<ReceiveState> emit) async {
    final currentAddress = state.isBitcoin
        ? state.bitcoinAddress
        : state.liquidAddress;
    if (currentAddress == null && _pendingNewAddressWallet == null) return;

    final wallet = _pendingNewAddressWallet ?? state.wallet;
    if (wallet == null) {
      log.warning('New address requested with no wallet selected');
      emit(state.copyWith(failure: const ReceiveAddressUnavailableFailure()));
      return;
    }

    final generation = _invalidateTransactionObservation();
    emit(state.copyWith(tx: null, revealedAddressGeneration: null));
    _pendingNewAddressWallet = wallet;
    final walletId = wallet.id;
    final type = state.type;
    emit(
      _withoutPayjoin().copyWith(
        bitcoinAddress: null,
        liquidAddress: null,
        addressLabels: const [],
        failure: null,
      ),
    );

    WalletAddress address;
    switch (type) {
      case ReceiveType.bitcoin:
        PayjoinReceiverSession? payjoin;
        // A new address needs its own payjoin session, so whether it will
        //  carry a pj= endpoint is unsettled again until the block below.
        emit(state.copyWith(payjoinAttemptSettled: false));
        final addressResult = await _prepareReceiveAddressUsecase.execute(
          walletId: walletId,
          generateNew: true,
        );
        if (generation != _receiveGeneration || emit.isDone) return;
        switch (addressResult) {
          case Ok(:final value):
            if (state.wallet?.id != walletId || state.type != type) return;
            if (identical(_pendingNewAddressWallet, wallet)) {
              _pendingNewAddressWallet = null;
            }
            address = value;
            emit(
              state.copyWith(
                bitcoinAddress: address,
                revealedAddressGeneration: generation,
              ),
            );
          case Err(:final failure):
            if (state.wallet?.id != walletId || state.type != type) return;
            // Release the QR: no new address means no new payjoin session
            //  either, so nothing further will settle it.
            emit(state.copyWith(failure: failure, payjoinAttemptSettled: true));
            return;
        }
        // If a new address is generated, we need to update the payjoin
        // receiver as well, but only if the wallet is eligible (see
        // _isPayjoinEligible / _onBitcoinStarted).
        //
        // Same fail-closed handling as _onBitcoinStarted.
        final bool payjoinEnabled;
        final int? payjoinMinAmountSat;
        final policyResult = await _getReceivePayjoinPolicyUsecase.execute();
        if (generation != _receiveGeneration || emit.isDone) return;
        switch (policyResult) {
          case Ok(:final value):
            payjoinEnabled = value.enabled;
            payjoinMinAmountSat = value.minimumAmountSat;
          case Err():
            // Logged by the use-case; fail closed.
            payjoinEnabled = false;
            payjoinMinAmountSat = null;
        }
        if (state.wallet?.id != walletId || state.type != type) return;
        emit(
          state.copyWith(
            payjoinGloballyEnabled: payjoinEnabled,
            payjoinMinAmountSat: payjoinMinAmountSat,
          ),
        );
        if (_isPayjoinEligible(wallet, payjoinEnabled)) {
          final result = await _receiveWithPayjoinUsecase.execute(
            walletId: walletId,
            network: wallet.bitcoinNetwork,
            address: address.address,
          );
          if (generation != _receiveGeneration || emit.isDone) return;
          if (state.wallet?.id != walletId || state.type != type) return;
          switch (result) {
            case Ok(:final value):
              // Same belt-and-suspenders re-check as
              //  _onPayjoinSettingChanged: the setting could have been
              //  toggled off while the directory round trip above was in
              //  flight — never arm a watcher and surface a pj= QR that the
              //  (already-updated) chip says is disabled.
              if (state.payjoinGloballyEnabled == payjoinEnabled) {
                payjoin = value;
                _watchPayjoin(payjoin);
              }
            case Err():
              // See _onBitcoinStarted: logged, not stored — only the fact
              //  that the attempt is over affects the screen.
              break;
          }
        }

        if (state.wallet?.id != walletId || state.type != type) return;
        emit(
          state.copyWith(
            bitcoinAddress: address,
            payjoin: payjoin,
            isWaitingForPayjoinSender: _waitForPayjoinSender(payjoin),
            // Settled whether or not a session was created, and whether or
            //  not the wallet was eligible for one.
            payjoinAttemptSettled: true,
          ),
        );

      case ReceiveType.liquid:
        final addressResult = await _prepareReceiveAddressUsecase.execute(
          walletId: walletId,
          generateNew: true,
        );
        if (generation != _receiveGeneration || emit.isDone) return;
        switch (addressResult) {
          case Ok(:final value):
            if (state.wallet?.id != walletId || state.type != type) return;
            if (identical(_pendingNewAddressWallet, wallet)) {
              _pendingNewAddressWallet = null;
            }
            address = value;
            emit(
              state.copyWith(
                liquidAddress: address,
                revealedAddressGeneration: generation,
              ),
            );
          case Err(:final failure):
            if (state.wallet?.id != walletId || state.type != type) return;
            emit(state.copyWith(failure: failure));
            return;
        }
      default:
        // No other receive types have addresses, so we don't need to do anything here.
        return;
    }

    // We have to start listening for transactions to this new address now
    _watchWalletTransactionToAddress(
      walletId: walletId,
      address: address.address,
    );
  }

  Future<void> _onPayjoinUpdated(
    ReceivePayjoinUpdated event,
    Emitter<ReceiveState> emit,
  ) async {
    final updatedPayjoin = event.payjoin;
    if (updatedPayjoin.isExpired &&
        !updatedPayjoin.hasOriginalTransaction &&
        state.payjoin?.id == updatedPayjoin.id) {
      emit(_withoutPayjoin());
      if (state.payjoinGloballyEnabled == true) {
        await _onPayjoinSettingChanged(
          const ReceivePayjoinSettingChanged(true),
          emit,
        );
      }
      return;
    }
    // Make sure the state is a Bitcoin state and the correct payjoin is updated
    if (state.type == ReceiveType.bitcoin &&
        state.payjoin?.id != null &&
        updatedPayjoin.id == state.payjoin!.id) {
      emit(
        state.copyWith(
          payjoin: updatedPayjoin,
          isWaitingForPayjoinSender: _waitForPayjoinSender(updatedPayjoin),
        ),
      );
    }
  }

  void _onPayjoinSenderWaitElapsed(
    ReceivePayjoinSenderWaitElapsed event,
    Emitter<ReceiveState> emit,
  ) {
    if (event.sessionId != state.payjoin?.id) return;
    _payjoinSenderWaitTimer = null;
    // The timer runs on the monotonic clock while the deadline is wall time:
    // if the wall clock has not reached it yet, this rearms for the rest.
    emit(
      state.copyWith(
        isWaitingForPayjoinSender: _waitForPayjoinSender(state.payjoin),
      ),
    );
  }

  /// User tapped the payjoin toggle on the receive screen. Persists the new
  /// value to the global policy; the resulting policy stream event flows back
  /// in as [ReceivePayjoinSettingChanged], which creates or clears the session.
  Future<void> _onPayjoinToggled(
    ReceivePayjoinToggled event,
    Emitter<ReceiveState> emit,
  ) async {
    emit(state.copyWith(failure: null));
    final result = await _setReceivePayjoinEnabledUsecase.execute(
      event.enabled,
      requestConsent: event.requestConsent,
    );
    switch (result) {
      case Ok(:final value):
        add(ReceivePayjoinSettingChanged(value));
      case Err(:final failure):
        emit(state.copyWith(failure: failure));
    }
  }

  void _onPayjoinMinAmountChanged(
    ReceivePayjoinMinAmountChanged event,
    Emitter<ReceiveState> emit,
  ) {
    emit(state.copyWith(payjoinMinAmountSat: event.amountSat));
  }

  /// Reacts live to the global payjoin setting changing (see the
  /// constructor's subscription): creates or clears the payjoin receiver
  /// session for the CURRENTLY displayed bitcoin address without requiring
  /// the user to leave and re-enter the receive screen. A no-op outside the
  /// bitcoin flow, or before a wallet/address is loaded — _onBitcoinStarted
  /// picks up the freshly-read setting on the next entry regardless.
  Future<void> _onPayjoinSettingChanged(
    ReceivePayjoinSettingChanged event,
    Emitter<ReceiveState> emit,
  ) async {
    emit(state.copyWith(payjoinGloballyEnabled: event.enabled));

    final wallet = state.wallet;
    final bitcoinAddress = state.bitcoinAddress;
    if (state.type != ReceiveType.bitcoin ||
        wallet == null ||
        bitcoinAddress == null) {
      return;
    }

    if (state.payjoin == null && _isPayjoinEligible(wallet, event.enabled)) {
      PayjoinReceiverSession? payjoin;
      // Toggling payjoin on re-opens the question for the address already on
      //  screen, so the QR waits again rather than flipping from a plain
      //  address to a pj= BIP21 a moment later.
      emit(state.copyWith(payjoinAttemptSettled: false));
      final result = await _receiveWithPayjoinUsecase.execute(
        walletId: wallet.id,
        network: wallet.bitcoinNetwork,
        address: bitcoinAddress.address,
      );
      switch (result) {
        case Ok(:final value):
          // Belt-and-suspenders alongside restartable(): the setting could
          //  have changed again while the creation above was in flight
          //  (restartable() guards this handler's own emit() calls once a
          //  newer ReceivePayjoinSettingChanged starts, but doesn't stop the
          //  code running up to that point). Re-check against the CURRENT
          //  state before arming the watcher / emitting the session —
          //  otherwise a stale "enable" outcome could still surface a payjoin
          //  session (and a live watcher for it) after the setting was
          //  flipped back off.
          if (state.payjoinGloballyEnabled != event.enabled) {
            // Abandon the stale session but still release the QR: the
            //  attempt is over either way, and a newer handler (restartable)
            //  sets its own unsettled flag if it is creating another one.
            emit(state.copyWith(payjoinAttemptSettled: true));
            return;
          }
          payjoin = value;
          _watchPayjoin(payjoin);
        case Err():
          // See _onBitcoinStarted: logged, not stored.
          break;
      }
      emit(
        state.copyWith(
          payjoin: payjoin,
          payjoinAttemptSettled: true,
          isWaitingForPayjoinSender: _waitForPayjoinSender(payjoin),
        ),
      );
      return;
    }

    if (state.payjoin != null && !_isPayjoinEligible(wallet, event.enabled)) {
      final payjoinSubscription = _payjoinSubscription;
      _payjoinSubscription = null;
      emit(_withoutPayjoin());
      await payjoinSubscription?.cancel();
    }

    // Settles unconditionally, and this is load-bearing rather than tidy.
    //  restartable() cancels an in-flight enable handler, silently dropping
    //  the emits it had queued after it had already unsettled the flag. The
    //  handler that replaces it is usually this disable path, and it creates
    //  no session — so if it only settled inside the branch above (which
    //  needs state.payjoin != null, false when the cancelled handler never
    //  got to emit one) the flag would stay false forever and the QR would
    //  never render again. Toggling on then straight back off did exactly
    //  that.
    emit(state.copyWith(payjoinAttemptSettled: true));
  }

  Future<void> _onPayjoinOriginalTxBroadcasted(
    ReceivePayjoinOriginalTxBroadcasted event,
    Emitter<ReceiveState> emit,
  ) async {
    final payjoin = state.payjoin;
    // canOfferPayjoinFallback is a backstop against a stale UI snapshot:
    //  while the sender should be broadcasting the payjoin (or once the
    //  session resolved), broadcasting the original would race the sender's
    //  payjoin transaction spending the same inputs — either a no-op
    //  rejected by RBF's insufficient-fee rule (observed live) or, worse,
    //  replacing a payment that already carried a privacy benefit. The
    //  button's visibility is gated on the same getter, so this can never
    //  disagree with what the UI showed.
    if (state.type == ReceiveType.bitcoin &&
        payjoin != null &&
        payjoin.hasOriginalTransaction &&
        state.canOfferPayjoinFallback &&
        !state.isBroadcastingOriginalTransaction) {
      emit(
        state.copyWith(isBroadcastingOriginalTransaction: true, failure: null),
      );
      try {
        final result = await _broadcastOriginalTransactionUsecase.execute(
          payjoin.id,
        );
        switch (result) {
          // Pattern-matched, not cast: an unchecked `as` here would throw if the
          //  package ever returned a sender session, crashing the screen instead
          //  of leaving it on a still-valid payjoin.
          case Ok(value: final PayjoinReceiverSession session):
            emit(state.copyWith(payjoin: session));
          case Ok(:final value):
            log.warning(
              'Ignoring a non-receiver session from broadcastOriginal: '
              '${value.runtimeType}',
            );
          case Err(failure: ReceiveBroadcastOriginalTxUnavailableFailure()):
            // A competing transaction became visible after the button was shown.
            // Existing Payjoin and wallet watchers will converge the screen, so
            // there is nothing to tell the user.
            break;
          case Err(:final failure):
            emit(state.copyWith(failure: failure));
        }
      } finally {
        emit(state.copyWith(isBroadcastingOriginalTransaction: false));
      }
    }
  }

  Future<void> _onReceiveTransactionReceived(
    ReceiveTransactionReceived event,
    Emitter<ReceiveState> emit,
  ) async {
    final tx = event.tx;
    if (event.generation != _receiveGeneration ||
        tx.walletId != state.wallet?.id ||
        tx.network != state.wallet?.network) {
      return;
    }
    // The address watch emits the latest transaction for the address; `tx`
    // follows it so a replacement (RBF) takes over and settles instead.
    emit(state.copyWith(tx: tx, settlementTx: tx));
  }

  Future<void> _onSettlementObserved(
    ReceiveSettlementObserved event,
    Emitter<ReceiveState> emit,
  ) async {
    if (event.tx.txId != state.settlement?.txId) return;
    emit(state.copyWith(settlementTx: event.tx));
  }

  @override
  void onChange(Change<ReceiveState> change) {
    super.onChange(change);
    final settlement = change.nextState.settlement;
    if (settlement == change.currentState.settlement) return;
    _settlementSubscription?.cancel();
    _settlementSubscription = settlement == null
        ? null
        : _watchReceiveSettlementUsecase
              .execute(walletId: settlement.walletId, txId: settlement.txId)
              .listen((tx) {
                if (isClosed) return;
                add(ReceiveSettlementObserved(tx));
              });
  }

  Future<void> _onOrderSwapUpdated(
    ReceiveOrderSwapUpdated event,
    Emitter<ReceiveState> emit,
  ) async {
    final OrderSwapRecord orderSwap;
    switch (event.result) {
      case Ok(:final value):
        orderSwap = value;
      case Err(:final failure):
        emit(state.copyWith(failure: failure));
        return;
    }
    if (state.type != ReceiveType.lightning ||
        orderSwap.localId != state.orderSwap?.localId) {
      return;
    }
    emit(
      state.copyWith(
        orderSwap: orderSwap,
        failure: switch (orderSwap.localStatus) {
          OrderSwapLocalStatus.expired => const ReceiveSwapUnavailableFailure(
            'Exchange order expired',
          ),
          OrderSwapLocalStatus.failed => const ReceiveSwapUnavailableFailure(
            'Exchange order failed',
          ),
          OrderSwapLocalStatus.refunded => const ReceiveSwapUnavailableFailure(
            'Exchange order refunded',
          ),
          _ => state.failure,
        },
      ),
    );
    if (orderSwap.localStatus == OrderSwapLocalStatus.completed) {
      // Awaited, so a slow sync delays the next order-swap event — kept as
      //  it is on develop rather than changed here, since making it
      //  unawaited would alter ordering for every consumer of this handler.
      //
      //  A failed sync is dropped though (the use-case logs it): the swap
      //  already completed, and the balance reconciles on the next sync
      //  anyway, so there is nothing to tell the user.
      await _refreshAfterLightningPayment();
    }
  }

  /// Creates the invoice through a Boltz reverse swap when the swap route
  /// starts with Boltz. Returns true when Boltz handled the request — the
  /// swap exists or its failure was surfaced — and false when the exchange
  /// path should run instead: the route is exchange-only, or the creation
  /// POST had an eligible outage and the user opted into the exchange fallback.
  Future<bool> _receiveLightningViaBoltz({
    required ReceiveWallet wallet,
    required int amountSat,
    required ReceiveAmountConversion? conversion,
    required String note,
    required int generation,
    required Emitter<ReceiveState> emit,
  }) async {
    final route = await _getReceiveSwapRouteUsecase.execute();
    if (generation != _receiveGeneration || emit.isDone) return true;
    if (!route.startsWithBoltz) return false;
    final created = await _createBoltzReceiveSwapUsecase.execute(
      wallet: wallet,
      amountSat: amountSat,
      note: note,
    );
    if (generation != _receiveGeneration || emit.isDone) return true;
    switch (created) {
      case Ok(:final value):
        _watchLightningSwap(value.id);
        final receiveAddress = value.receiveAddress;
        if (receiveAddress != null) {
          _watchWalletTransactionToAddress(
            walletId: wallet.id,
            address: receiveAddress,
          );
          if (note.isNotEmpty) {
            final _ = await _receive.saveAddressNote(
              address: receiveAddress,
              walletId: wallet.id,
              note: note,
            );
          }
        }
        emit(
          state.copyWith(
            confirmedAmountSat: amountSat,
            confirmedConversion: conversion,
            confirmedNote: note,
            lightningSwap: value,
            creatingSwap: false,
          ),
        );
        return true;
      case Err(:final failure):
        emit(
          state.copyWith(
            creatingSwap: false,
            failure: failure.toReceiveFailure(amountSat: amountSat),
          ),
        );
        return true;
    }
  }

  Future<void> _onLightningSwapUpdated(
    ReceiveLightningSwapUpdated event,
    Emitter<ReceiveState> emit,
  ) async {
    final swap = event.swap;
    if (state.type != ReceiveType.lightning ||
        swap is! LnReceiveSwap ||
        swap.id != state.lightningSwap?.id) {
      return;
    }
    emit(
      state.copyWith(
        lightningSwap: swap,
        failure: swap.wasDirectPayment
            ? state.failure
            : switch (swap.status) {
                SwapStatus.expired => const ReceiveSwapUnavailableFailure(
                  'Boltz swap expired',
                ),
                SwapStatus.failed => const ReceiveSwapUnavailableFailure(
                  'Boltz swap failed',
                ),
                _ => state.failure,
              },
      ),
    );
    if (swap.status == SwapStatus.completed) {
      await _refreshAfterLightningPayment();
    }
  }

  /// The note previously saved against [address], so the receive note tile
  /// and the note bottom sheet pre-fill with it.
  ///
  /// Degrades to an empty note on failure rather than surfacing one: a
  /// missing pre-fill is a cosmetic loss, and blocking the receive screen
  /// over it would be worse than the problem.
  Future<String> _loadAddressLabel(String address) async {
    final result = await _receive.loadAddressNote(address);
    return switch (result) {
      Ok(:final value) => value,
      Err() => '',
    };
  }

  /// The private labels on [address]; none when they cannot be read, for
  /// the same reason as [_loadAddressLabel].
  Future<List<String>> _loadAddressLabels(String address) async {
    final result = await _receive.addressLabels(address);
    return switch (result) {
      Ok(:final value) => value,
      Err() => const [],
    };
  }

  /// Suggestion chips for the note bottom sheet. Degrades to no suggestions
  /// on failure, for the same reason as [_loadAddressLabel].
  Future<Set<String>> fetchDistinctLabels() async {
    final result = await _receive.addressNoteSuggestions();
    return switch (result) {
      Ok(:final value) => value,
      Err() => <String>{},
    };
  }

  void _watchPayjoin(PayjoinReceiverSession payjoin) {
    // Cancel the previous subscription if it exists
    _payjoinSubscription?.cancel();
    // The receive flow only deals with the receiver side of a payjoin
    //  (WatchPayjoinUsecase now emits senders too, for the send flow).
    _payjoinSubscription = _watchPayjoinUsecase
        .execute(ids: [payjoin.id], network: payjoin.network)
        .listen((result) {
          // cancel() stops FUTURE events but not one already in flight on the
          //  microtask queue; the repository's poll/expiry timers outlive
          //  this bloc, so an event can arrive after close(). Never add to a
          //  closed bloc (it throws).
          if (isClosed) return;
          switch (result) {
            case Ok(:final value):
              // The receive flow only deals with the receiver side of a payjoin
              //  (WatchPayjoinUsecase also emits senders, for the send flow).
              if (value is! PayjoinReceiverSession) return;
              log.info(
                '[ReceiveBloc] Watched payjoin ${value.id} updated: ${value.status}',
              );
              add(ReceivePayjoinUpdated(value));
            case Err():
              // Dropped rather than surfaced (the use-case logs it): the session
              //  on screen stays valid and the next poll can still succeed, so
              //  there is nothing actionable to tell the user.
              break;
          }
        });
  }

  int _invalidateTransactionObservation() {
    _receiveGeneration++;
    _walletTransactionSubscription?.cancel();
    _walletTransactionSubscription = null;
    return _receiveGeneration;
  }

  void _watchWalletTransactionToAddress({
    required String walletId,
    required String address,
  }) {
    final generation = _receiveGeneration;
    _walletTransactionSubscription?.cancel();
    _walletTransactionSubscription = _transactions
        .watchWalletTransactionByAddress(walletId: walletId, toAddress: address)
        .listen((tx) {
          // See _watchPayjoin's guard above for why this is needed.
          if (isClosed) return;
          if (generation != _receiveGeneration) return;
          add(ReceiveTransactionReceived(tx, generation: generation));
        });
  }

  void _watchOrderSwap(String localId) {
    _orderSwapSubscription?.cancel();
    _orderSwapSubscription = _watchReceiveOrderSwapUsecase
        .execute(localId)
        .listen((result) {
          if (isClosed) return;
          add(ReceiveOrderSwapUpdated(result));
        });
  }

  Future<Result<ReceiveWallet?, ReceiveFailure>> _admitEntry(
    ReceiveWallet? entry,
  ) async {
    if (entry == null) return const Ok(null);
    return _resolveEntry(entry);
  }

  void _watchLightningSwap(String swapId) {
    _lightningSwapSubscription?.cancel();
    _lightningSwapSubscription = _watchSwapUsecase.execute(swapId).listen((
      result,
    ) {
      if (isClosed) return;
      switch (result) {
        case Ok(:final value):
          add(ReceiveLightningSwapUpdated(value));
        case Err(:final failure):
          // Nothing here models a stopped swap watch yet: the row and its
          // status stay as they are and entering the screen re-subscribes.
          // Type only, so the shareable log carries no swap detail.
          log.warning(
            '[ReceiveBloc] swap watch stopped (${failure.runtimeType})',
          );
      }
    });
  }

  Future<void> _stopWatchingLightningSwaps() async {
    final orderSwapSubscription = _orderSwapSubscription;
    final lightningSwapSubscription = _lightningSwapSubscription;
    _orderSwapSubscription = null;
    _lightningSwapSubscription = null;
    await Future.wait([
      orderSwapSubscription?.cancel() ?? Future.value(),
      lightningSwapSubscription?.cancel() ?? Future.value(),
    ]);
  }
}

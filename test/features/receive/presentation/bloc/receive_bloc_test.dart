import 'package:swap_feature/testing.dart';
import 'package:swaps/order_swaps.dart';
import 'package:bull_pricer/bull_pricer.dart';
import 'package:labels/labels.dart';
import 'package:primitives/primitives.dart' as primitives;
import 'package:preferences/preferences.dart';

import 'dart:async';

import 'package:transactions/testing.dart'
    show
        WalletTransactionRepository,
        WatchWalletTransactionByAddressUsecase,
        walletHistoryEvents;
import 'package:sync/sync.dart' show WalletKey, WalletRevision;
import 'package:sync/testing.dart';

import 'dart:typed_data';

import 'package:primitives/primitives.dart' show SignerEntity;
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, BitcoinUnit, Err, Ok, Result, ScriptType;
import 'package:primitives/primitives.dart' show Network, LiquidNetwork;
import 'package:transactions/transactions.dart';
import 'package:receive/receive.dart';
import 'package:address_view/address_view.dart';
import 'package:receive/testing.dart';
import 'package:swaps/swaps.dart' as swaps;
import 'package:swaps/swaps.dart' show SwapRoute;
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fake_async/fake_async.dart';
import 'package:mocktail/mocktail.dart';
import 'package:bull_payjoin/bull_payjoin.dart';

class _MockGetReceiveSwapLimitsUsecase extends Mock
    implements GetReceiveSwapLimitsUsecase {}

class _MockSettings extends Mock implements Preferences {}

class _MockGetReceiveWalletsUsecase extends Mock
    implements GetReceiveWalletsUsecase {}

class _MockPrepareReceiveAddressUsecase extends Mock
    implements PrepareReceiveAddressUsecase {}

class _MockCreateReceiveOrderSwapUsecase extends Mock
    implements CreateReceiveOrderSwapUsecase {}

class _MockGetReceiveSwapRouteUsecase extends Mock
    implements GetReceiveSwapRouteUsecase {}

class _MockCreateBoltzReceiveSwapUsecase extends Mock
    implements CreateBoltzReceiveSwapUsecase {}

class _MockWatchSwapUsecase extends Mock implements swaps.WatchSwapUsecase {}

class _MockReceiveWithPayjoinUsecase extends Mock
    implements ReceiveWithPayjoinUsecase {}

class _MockBroadcastOriginalTransactionUsecase extends Mock
    implements BroadcastOriginalTransactionUsecase {}

class _MockWatchPayjoinUsecase extends Mock implements WatchPayjoinUsecase {}

class _MockWatchWalletTransactionByAddressUsecase extends Mock
    implements Transactions {}

class _MockWatchReceiveOrderSwapUsecase extends Mock
    implements WatchReceiveOrderSwapUsecase {}

class _MockWatchReceivePayjoinEnabledUsecase extends Mock
    implements WatchReceivePayjoinEnabledUsecase {}

class _MockGetReceivePayjoinPolicyUsecase extends Mock
    implements GetReceivePayjoinPolicyUsecase {}

class _MockSetReceivePayjoinEnabledUsecase extends Mock
    implements SetReceivePayjoinEnabledUsecase {}

class _MockWatchReceivePayjoinMinAmountUsecase extends Mock
    implements WatchReceivePayjoinMinAmountUsecase {}

class _LateOrderSwapStream
    extends Stream<Result<OrderSwapRecord, ReceiveFailure>> {
  void Function(Result<OrderSwapRecord, ReceiveFailure>)? _onData;

  void emit(OrderSwapRecord record) => _onData?.call(Ok(record));

  @override
  StreamSubscription<Result<OrderSwapRecord, ReceiveFailure>> listen(
    void Function(Result<OrderSwapRecord, ReceiveFailure> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    _onData = onData;
    return _NoopSubscription<Result<OrderSwapRecord, ReceiveFailure>>();
  }
}

class _NoopSubscription<T> implements StreamSubscription<T> {
  _NoopSubscription({Future<void>? cancelFuture})
    : _cancelFuture = cancelFuture ?? Future<void>.value();

  final Future<void> _cancelFuture;

  @override
  Future<void> cancel() => _cancelFuture;

  @override
  void onData(void Function(T data)? handleData) {}

  @override
  void onError(Function? handleError) {}

  @override
  void onDone(void Function()? handleDone) {}

  @override
  void pause([Future<void>? resumeSignal]) {}

  @override
  void resume() {}

  @override
  bool get isPaused => false;

  @override
  Future<E> asFuture<E>([E? futureValue]) async => futureValue as E;
}

class _ControlledCancelPayjoinStream
    extends Stream<Result<PayjoinSession, ReceiveFailure>> {
  _ControlledCancelPayjoinStream(this.cancelFuture);

  final Future<void> cancelFuture;

  @override
  StreamSubscription<Result<PayjoinSession, ReceiveFailure>> listen(
    void Function(Result<PayjoinSession, ReceiveFailure> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _NoopSubscription(cancelFuture: cancelFuture);
}

// Defaults to a confirmed balance: most tests in this file are about the
// isPayjoinEnabled/proposal-state gating, not the balance one. The
// balance-eligibility tests override it explicitly.
// confirmedBalanceSat mirrors balanceSat by default: these tests are about
// the isPayjoinEnabled/eligibility gating, not the confirmed-vs-unconfirmed
// distinction, so keeping the two in lockstep here avoids every
// payjoin-creating test failing for a reason unrelated to what it names.
// confirmedBalanceSat is a separate optional override so a test can build a
// wallet with unconfirmed-only funds (balanceSat > 0, confirmedBalanceSat ==
// 0) to cover the accepted unconfirmed-only case.
ReceiveWallet _testWallet({
  String origin = 'w1',
  BigInt? balanceSat,
  BigInt? confirmedBalanceSat,
  Network network = BitcoinNetwork.mainnet,
  SignerEntity signer = SignerEntity.local,
}) => ReceiveWallet(
  id: network.env == primitives.NetworkEnv.regtest ? '$origin:regtest' : origin,
  network: network,
  scriptType: ScriptType.bip84,
  signsLocally: signer == SignerEntity.local,
  signerDevice: null,
  balanceSat: balanceSat ?? BigInt.from(50000),
  confirmedBalanceSat: confirmedBalanceSat ?? balanceSat ?? BigInt.from(50000),
);

WalletAddress _testAddress({String walletId = 'w1'}) => WalletAddress(
  walletId: walletId,
  index: 0,
  address: 'bc1qtest',
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

PayjoinReceiverSession _receiver({
  String id = 'pj1',
  String walletId = 'w1',
  Uint8List? originalTxBytes,
  String? proposalPsbt,
  PayjoinStatus status = PayjoinStatus.started,
  DateTime? fallbackAvailableAt,
}) => PayjoinReceiverSession(
  status: status,
  id: id,
  network: BitcoinNetwork.mainnet,
  walletId: walletId,
  payjoinUri: 'bitcoin:bc1qtest?pj=https://payjo.in',
  createdAt: DateTime(2026),
  expiresAt: DateTime(2026).add(const Duration(minutes: 1)),
  hasOriginalTransaction: originalTxBytes != null,
  hasProposal: proposalPsbt != null,
  fallbackAvailableAt: fallbackAvailableAt,
);

swaps.LnReceiveSwap _boltzReceiveSwap({
  String id = 'boltz-1',
  swaps.SwapStatus status = swaps.SwapStatus.pending,
  swaps.SwapType type = swaps.SwapType.lightningToLiquid,
  String receiveWalletId = 'w1',
  Network network = LiquidNetwork.testnet,
  String invoice = 'lntb10u1boltz',
  String receiveAddress = 'tlq1-claim',
}) => swaps.Swap.lnReceive(
  id: id,
  keyIndex: 0,
  type: type,
  status: status,
  network: network,
  creationTime: DateTime.utc(2026),
  receiveWalletId: receiveWalletId,
  invoice: invoice,
  receiveAddress: receiveAddress,
) as swaps.LnReceiveSwap;

class _MockReceive extends Mock implements Receive {}

class _MockLabels extends Mock implements Labels {}

class _MockTransactions extends Mock implements WalletTransactionRepository {}

class _DelayedAnimations implements PaymentAnimationPreferencesReader {
  final read = Completer<Result<bool, PreferencesFailure>>();

  @override
  Future<Result<bool, PreferencesFailure>> readShowPaymentAnimations() =>
      read.future;
}

void main() {
  late _MockReceive receive;
  late _MockGetReceiveWalletsUsecase getWallets;
  var lightningRefreshes = 0;
  late _MockPrepareReceiveAddressUsecase getReceiveAddress;
  late _MockReceiveWithPayjoinUsecase receiveWithPayjoin;
  late _MockBroadcastOriginalTransactionUsecase broadcastOriginalTransaction;
  late _MockWatchPayjoinUsecase watchPayjoin;
  late _MockWatchWalletTransactionByAddressUsecase watchWalletTransaction;
  late _MockWatchReceivePayjoinEnabledUsecase watchPayjoinEnabledChanges;
  late _MockGetReceivePayjoinPolicyUsecase getPayjoinPolicy;
  late _MockSetReceivePayjoinEnabledUsecase setPayjoinEnabled;
  late _MockWatchReceivePayjoinMinAmountUsecase watchPayjoinMinAmount;
  late _MockCreateReceiveOrderSwapUsecase createOrderSwap;
  late _MockWatchReceiveOrderSwapUsecase watchOrderSwap;
  late _MockGetReceiveSwapRouteUsecase getSwapRoute;
  late _MockGetReceiveSwapLimitsUsecase getSwapLimits;
  late _MockCreateBoltzReceiveSwapUsecase createBoltzSwap;
  late _MockWatchSwapUsecase watchSwap;
  late StreamController<bool> payjoinEnabledChangeController;
  late StreamController<int> payjoinMinAmountChangeController;

  setUpAll(() {
    registerFallbackValue(_receiver());
    registerFallbackValue(_testWallet());
    registerFallbackValue(BitcoinNetwork.mainnet);
  });

  ReceiveBloc buildBloc({
    ReceiveWallet? wallet,
    bool withPresetWallet = true,
    Transactions? observation,
    Preferences? settings,
    Future<Result<ReceiveWallet, ReceiveFailure>> Function(ReceiveWallet)?
    resolveEntry,
    ReadReceivePaymentAnimationsUsecase? readPaymentAnimations,
  }) {
    if (settings != null) {
      final operations = Receive.open(
        addresses: _ReceiveAddressView(),
        labels: _MockLabels(),
        preferences: settings,
        readPrice: Pricer.getIndexPrice,
        readPrices: Pricer.getIndexPrices,
      );
      when(
        () => receive.settings(
          mode: any(named: 'mode'),
          selectedNetwork: any(named: 'selectedNetwork'),
        ),
      ).thenAnswer(
        (call) => operations.settings(
          mode: call.namedArguments[#mode] as ReceiveNetworkType?,
          selectedNetwork:
              call.namedArguments[#selectedNetwork] as primitives.Network?,
        ),
      );
    }
    return ReceiveBloc(
      getReceiveSwapLimitsUsecase: getSwapLimits,
      getReceiveWalletsUsecase: getWallets,
      resolveEntry: resolveEntry ?? (wallet) async => Ok(wallet),
      refreshAfterLightningPayment: () async {
        lightningRefreshes++;
      },
      receive: receive,
      watchReceiveSettlementUsecase: _NoSettlement(),
      pollAmountQuotes: false,
      prepareReceiveAddressUsecase: getReceiveAddress,
      createReceiveOrderSwapUsecase: createOrderSwap.execute,
      getReceiveSwapRouteUsecase: getSwapRoute,
      createBoltzReceiveSwapUsecase: createBoltzSwap,
      watchSwapUsecase: watchSwap,
      receiveWithPayjoinUsecase: receiveWithPayjoin,
      broadcastOriginalTransactionUsecase: broadcastOriginalTransaction,
      watchPayjoinUsecase: watchPayjoin,
      transactions: observation ?? watchWalletTransaction,
      watchReceiveOrderSwapUsecase: watchOrderSwap,
      watchReceivePayjoinEnabledUsecase: watchPayjoinEnabledChanges,
      watchReceivePayjoinMinAmountUsecase: watchPayjoinMinAmount,
      getReceivePayjoinPolicyUsecase: getPayjoinPolicy,
      setReceivePayjoinEnabledUsecase: setPayjoinEnabled,
      wallet: withPresetWallet ? (wallet ?? _testWallet()) : null,
      readPaymentAnimationsUsecase: readPaymentAnimations,
    );
  }

  setUp(() {
    receive = _MockReceive();
    when(receive.addressNoteSuggestions)
        .thenAnswer((_) async => const Ok(<String>{}));
    getSwapLimits = _MockGetReceiveSwapLimitsUsecase();
    when(() => getSwapLimits.execute(isLiquid: any(named: 'isLiquid')))
        .thenAnswer(
          (_) async =>
              const Ok(swaps.SwapLimits(min: 1, max: 2100000000000000)),
        );
    getWallets = _MockGetReceiveWalletsUsecase();
    lightningRefreshes = 0;
    when(() => getWallets.execute(onlyBitcoin: true))
        .thenAnswer((_) async => Ok([_testWallet(origin: 'default-btc')]));
    getReceiveAddress = _MockPrepareReceiveAddressUsecase();
    receiveWithPayjoin = _MockReceiveWithPayjoinUsecase();
    broadcastOriginalTransaction = _MockBroadcastOriginalTransactionUsecase();
    watchPayjoin = _MockWatchPayjoinUsecase();
    watchWalletTransaction = _MockWatchWalletTransactionByAddressUsecase();
    createOrderSwap = _MockCreateReceiveOrderSwapUsecase();
    watchOrderSwap = _MockWatchReceiveOrderSwapUsecase();
    getSwapRoute = _MockGetReceiveSwapRouteUsecase();
    when(() => getSwapRoute.execute())
        .thenAnswer((_) async => SwapRoute.exchange);
    createBoltzSwap = _MockCreateBoltzReceiveSwapUsecase();
    watchSwap = _MockWatchSwapUsecase();
    when(() => watchSwap.execute(any()))
        .thenAnswer((_) => const Stream.empty());
    watchPayjoinEnabledChanges = _MockWatchReceivePayjoinEnabledUsecase();
    getPayjoinPolicy = _MockGetReceivePayjoinPolicyUsecase();
    payjoinEnabledChangeController = StreamController<bool>.broadcast();
    payjoinMinAmountChangeController = StreamController<int>.broadcast();
    when(() => watchPayjoinEnabledChanges.execute())
        .thenAnswer((_) => payjoinEnabledChangeController.stream);
    when(() => getPayjoinPolicy.execute()).thenAnswer(
      (_) async => const Ok((enabled: true, minimumAmountSat: 10000)),
    );
    watchPayjoinMinAmount = _MockWatchReceivePayjoinMinAmountUsecase();
    when(() => watchPayjoinMinAmount.execute())
        .thenAnswer((_) => payjoinMinAmountChangeController.stream);
    setPayjoinEnabled = _MockSetReceivePayjoinEnabledUsecase();
    // Toggling persists to settings, which in the real app feeds back via the
    //  change stream; the tests emit on payjoinEnabledChangeController to
    //  simulate that round-trip explicitly.
    when(
      () => setPayjoinEnabled.execute(
        any(),
        requestConsent: any(named: 'requestConsent'),
      ),
    ).thenAnswer((_) async => const Ok<bool, ReceiveFailure>(true));

    // Payjoin is enabled by default here so the guard group can create a
    // session; the gated group overrides this stub to disable it.
    when(
      () => receive.settings(
        mode: any(named: 'mode'),
        selectedNetwork: any(named: 'selectedNetwork'),
      ),
    ).thenAnswer(
      (_) async => const Ok(
        ReceiveDisplayPreferences(
          bitcoinUnit: BitcoinUnit.sats,
          currencyCode: 'USD',
        ),
      ),
    );
    when(
      () => receive.convertAmount(
        amountSat: any(named: 'amountSat'),
        currencyCode: any(named: 'currencyCode'),
      ),
    ).thenAnswer((_) async => const Ok(1.0));
    when(() => getReceiveAddress.execute(walletId: any(named: 'walletId')))
        .thenAnswer((_) async => Ok(_testAddress()));
    when(
      () => receiveWithPayjoin.execute(
        walletId: any(named: 'walletId'),
        network: any(named: 'network'),
        address: any(named: 'address'),
      ),
    ).thenAnswer((_) async => Ok(_receiver()));
    when(() => receive.loadAddressNote(any()))
        .thenAnswer((_) async => const Ok(''));
    when(() => receive.addressLabels(any()))
        .thenAnswer((_) async => const Ok(<String>[]));
    when(
      () => receive.saveAddressNote(
        address: any(named: 'address'),
        walletId: any(named: 'walletId'),
        note: any(named: 'note'),
      ),
    ).thenAnswer((_) async => const Ok(null));
    // WatchPayjoinUsecase.execute returns package session updates.
    when(
      () => watchPayjoin.execute(
        ids: any(named: 'ids'),
        network: any(named: 'network'),
      ),
    ).thenAnswer(
      (_) => const Stream<Result<PayjoinSession, ReceiveFailure>>.empty(),
    );
    when(
      () => watchWalletTransaction.watchWalletTransactionByAddress(
        walletId: any(named: 'walletId'),
        toAddress: any(named: 'toAddress'),
      ),
    ).thenAnswer((_) => const Stream.empty());
  });

  tearDown(() async {
    await payjoinEnabledChangeController.close();
    await payjoinMinAmountChangeController.close();
  });

  test(
    'the animations preference is unknown until read, then emitted',
    () async {
      final reader = _DelayedAnimations();
      final bloc = buildBloc(
        readPaymentAnimations: ReadReceivePaymentAnimationsUsecase(reader),
      );
      addTearDown(bloc.close);
      expect(bloc.state.showPaymentAnimations, isNull);
      reader.read.complete(const Ok(false));
      await bloc.stream.firstWhere((s) => s.showPaymentAnimations != null);
      expect(bloc.state.showPaymentAnimations, isFalse);
    },
  );

  test('without a reader the animations stay on from the start', () {
    final bloc = buildBloc();
    addTearDown(bloc.close);
    expect(bloc.state.showPaymentAnimations, isTrue);
  });

  test(
    'a preset Bitcoin receive still discovers the chain wallet choices',
    () async {
      final first = _testWallet(origin: 'first');
      final second = _testWallet(origin: 'second');
      when(() => getWallets.execute(onlyBitcoin: true))
          .thenAnswer((_) async => Ok([first, second]));
      final bloc = buildBloc(wallet: first);
      addTearDown(bloc.close);
      bloc.add(ReceiveBitcoinStarted(first));
      await pumpEventQueue();
      expect(bloc.state.wallets.map((wallet) => wallet.id), [
        'first',
        'second',
      ]);
    },
  );

  test(
    'an explicit receive wallet choice overrides the entry wallet',
    () async {
      final first = _testWallet(origin: 'first');
      final second = _testWallet(origin: 'second');
      final bloc = buildBloc(wallet: first);
      addTearDown(bloc.close);
      bloc.add(ReceiveBitcoinStarted(second));
      await pumpEventQueue();
      expect(bloc.state.wallet?.id, 'second');
    },
  );

  test('fiat requests above the protocol limit cannot become a QR', () async {
    final bloc = buildBloc();
    addTearDown(bloc.close);
    bloc.emit(
      ReceiveState(
        wallet: _testWallet(),
        walletAdmitted: true,
        type: ReceiveType.bitcoin,
        inputAmountCurrencyCode: 'sats',
      ),
    );
    bloc.add(
      ReceiveAmountEntryChanged(
        sats: BigInt.from(3000000000000000),
        currencyCode: 'USD',
        text: '3000000000000',
        rate: 100000,
        quotedAt: DateTime.utc(2026),
        isValid: true,
        isEdit: true,
      ),
    );
    await pumpEventQueue();
    expect(bloc.state.canConfirmAmount, isFalse);
    expect(bloc.state.failure, isA<ReceiveAmountAboveProtocolLimitFailure>());
    expect(bloc.state.confirmedAmountSat, isNull);
  });

  test('the QR freezes fiat metadata and a later unavailable quote blocks a new QR', () async {
    final bloc = buildBloc();
    addTearDown(bloc.close);
    bloc.emit(
      ReceiveState(
        wallet: _testWallet(),
        walletAdmitted: true,
        type: ReceiveType.bitcoin,
        inputAmountCurrencyCode: 'sats',
      ),
    );
    final at = DateTime.utc(2026, 11, 19, 14, 32);
    bloc.add(
      ReceiveAmountEntryChanged(
        sats: BigInt.from(10000),
        currencyCode: 'CAD',
        text: '12.50',
        rate: 125000,
        quotedAt: at,
        isValid: true,
        isEdit: true,
      ),
    );
    await pumpEventQueue();
    bloc.add(const ReceiveAmountConfirmed());
    await pumpEventQueue();
    final frozen = bloc.state.confirmedConversion;
    expect(bloc.state.confirmedAmountSat, 10000);
    expect(frozen?.enteredText, '12.50');
    expect(frozen?.quotedAt, at);
    bloc.add(
      ReceiveAmountEntryChanged(
        sats: BigInt.from(10000),
        currencyCode: 'CAD',
        text: '12.50',
        rate: null,
        quotedAt: null,
        isValid: false,
        isEdit: false,
      ),
    );
    await pumpEventQueue();
    expect(bloc.state.canConfirmAmount, isFalse);
    expect(bloc.state.confirmedConversion, same(frozen));
  });

  for (final preset in [false, true]) {
    for (final warm in [false, true]) {
      test(
        'regtest Lightning uses Boltz preset=$preset warm=$warm without an Exchange order',
        () async {
          final inner = _MockSettings();
          when(() => inner.fetch()).thenAnswer(
            (_) async => Ok(
              SettingsEntity(
                environment: preset ? Environment.mainnet : Environment.regtest,
                bitcoinUnit: BitcoinUnit.sats,
                currencyCode: 'USD',
              ),
            ),
          );
          final selected = _testWallet(network: BitcoinNetwork.regtest);
          final liquid = _testWallet(
            origin: 'liquid-regtest',
            network: LiquidNetwork.regtest,
          );
          final receiveWallet = preset ? selected : liquid;
          when(() => getWallets.execute(onlyBitcoin: true))
              .thenAnswer((_) async => Ok([selected]));
          when(() => getWallets.execute(onlyLiquid: true, onlyDefaults: true))
              .thenAnswer((_) async => Ok([liquid]));
          when(() => getSwapRoute.execute())
              .thenAnswer((_) async => SwapRoute.boltz);
          when(
            () => createBoltzSwap.execute(
              wallet: any(named: 'wallet'),
              amountSat: 1000,
              note: any(named: 'note'),
            ),
          ).thenAnswer(
            (_) async => Ok(
              _boltzReceiveSwap(
                type: preset
                    ? swaps.SwapType.lightningToBitcoin
                    : swaps.SwapType.lightningToLiquid,
                receiveWalletId: receiveWallet.id,
                network: preset
                    ? BitcoinNetwork.regtest
                    : LiquidNetwork.regtest,
                invoice: 'lnbcrt10u1public',
                receiveAddress: preset ? 'bcrt1public' : 'el1public',
              ),
            ),
          );
          final bloc = buildBloc(
            wallet: selected,
            withPresetWallet: preset,
            settings: inner,
          );
          addTearDown(bloc.close);
          if (warm) {
            when(
              () => receiveWithPayjoin.execute(
                walletId: selected.id,
                network: BitcoinNetwork.regtest,
                address: any(named: 'address'),
              ),
            ).thenAnswer(
              (_) async => const Err(
                ReceivePayjoinUnavailableFailure('fixture trust unavailable'),
              ),
            );
            final ready = bloc.stream.firstWhere(
              (state) =>
                  state.bitcoinUnit != null && state.payjoinAttemptSettled,
            );
            bloc.add(const ReceiveBitcoinStarted(null));
            await ready;
            verify(
              () => receiveWithPayjoin.execute(
                walletId: selected.id,
                network: BitcoinNetwork.regtest,
                address: any(named: 'address'),
              ),
            ).called(1);
          }
          final admitted = bloc.stream.firstWhere(
            (state) =>
                state.walletAdmitted && state.type == ReceiveType.lightning,
          );
          bloc.add(const ReceiveLightningStarted());
          await admitted;
          verifyNever(
            () => receiveWithPayjoin.execute(
              walletId: selected.id,
              network: BitcoinNetwork.regtest,
              address: any(named: 'address'),
            ),
          );
          verifyNoMoreInteractions(receiveWithPayjoin);
          expect(bloc.state.wallet, receiveWallet);
          expect(bloc.state.admissionFailure, isNull);
          final created = bloc.stream.firstWhere(
            (state) => state.lightningSwap != null,
          );
          bloc.add(const ReceiveAmountInputChanged('1000'));
          await pumpEventQueue();
          bloc.add(const ReceiveAmountConfirmed());
          await created;
          verifyNever(
            () => receiveWithPayjoin.execute(
              walletId: selected.id,
              network: BitcoinNetwork.regtest,
              address: any(named: 'address'),
            ),
          );
          verifyNoMoreInteractions(receiveWithPayjoin);
          expect(
            bloc.state.lightningSwap?.network,
            preset ? BitcoinNetwork.regtest : LiquidNetwork.regtest,
          );
          expect(bloc.state.confirmedAmountSat, 1000);
          verify(
            () => createBoltzSwap.execute(
              wallet: receiveWallet,
              amountSat: 1000,
              note: any(named: 'note'),
            ),
          ).called(1);
          verifyZeroInteractions(createOrderSwap);
          expect(
            primitives.NetworkCapabilities.supports(
              primitives.BitcoinNetwork.regtest,
              primitives.NetworkCapability.orderSwaps,
            ),
            isFalse,
          );
        },
      );
    }
  }

  test('Liquid regtest is admitted and reaches the Liquid wallet lookup', () async {
    final inner = _MockSettings();
    when(() => inner.fetch()).thenAnswer(
      (_) async => Ok(
        const SettingsEntity(
          environment: Environment.regtest,
          bitcoinUnit: BitcoinUnit.sats,
          currencyCode: 'USD',
        ),
      ),
    );
    final selected = _testWallet(network: BitcoinNetwork.regtest);
    when(() => getWallets.execute(onlyLiquid: true, onlyDefaults: true))
        .thenAnswer((_) async => const Ok([]));
    final bloc = buildBloc(wallet: selected, settings: inner);
    addTearDown(bloc.close);
    final settled = bloc.stream.firstWhere((s) => s.failure != null);

    bloc.add(const ReceiveLiquidStarted());
    await settled;

    expect(bloc.state.type, ReceiveType.liquid);
    expect(bloc.state.admissionFailure, isNull);
    // No default Liquid wallet in this catalog: the lookup ran and found none.
    expect(bloc.state.failure, isA<ReceiveAddressUnavailableFailure>());
    verify(() => getWallets.execute(onlyLiquid: true, onlyDefaults: true))
        .called(1);
  });

  test('Lightning admission refusal clears a stale admitted state', () async {
    final entry = _testWallet();
    final admission = Completer<Result<ReceiveWallet, ReceiveFailure>>();
    final bloc = buildBloc(
      wallet: entry,
      resolveEntry: (_) => admission.future,
    );
    addTearDown(bloc.close);

    bloc.add(const ReceiveLightningStarted());
    await pumpEventQueue();
    expect(bloc.state.type, ReceiveType.lightning);

    // Exercise the refusal's postcondition independently of the start reset.
    bloc.emit(bloc.state.copyWith(wallet: entry, walletAdmitted: true));
    const failure = ReceiveUnsupportedNetworkFailure();
    admission.complete(const Err(failure));
    await pumpEventQueue();

    expect(bloc.state.failure, same(failure));
    expect(bloc.state.wallet, isNull);
    expect(bloc.state.walletAdmitted, isFalse);
  });

  group('redesigned Lightning limits', () {
    test(
      'loads the destination limits and refuses creation below the minimum',
      () async {
        when(() => getSwapRoute.execute())
            .thenAnswer((_) async => SwapRoute.boltz);
        when(() => getSwapLimits.execute(isLiquid: any(named: 'isLiquid')))
            .thenAnswer(
              (_) async => const Ok(swaps.SwapLimits(min: 2000, max: 10000)),
            );
        final bloc = buildBloc();
        addTearDown(bloc.close);
        bloc.add(const ReceiveLightningStarted());
        await pumpEventQueue();
        expect(bloc.state.swapLimits?.min, 2000);
        bloc.add(const ReceiveAmountInputChanged('1000'));
        await pumpEventQueue();
        expect(bloc.state.canCreateInvoice, isFalse);
        bloc.add(const ReceiveAmountConfirmed());
        await pumpEventQueue();
        verifyNever(
          () => createBoltzSwap.execute(
            wallet: any(named: 'wallet'),
            amountSat: any(named: 'amountSat'),
            note: any(named: 'note'),
          ),
        );
      },
    );
    test(
      'a late Lightning limits result cannot change a new Bitcoin receive',
      () async {
        when(() => getSwapRoute.execute())
            .thenAnswer((_) async => SwapRoute.boltz);
        final pending = Completer<Result<swaps.SwapLimits, ReceiveFailure>>();
        when(() => getSwapLimits.execute(isLiquid: any(named: 'isLiquid')))
            .thenAnswer((_) => pending.future);
        final bloc = buildBloc();
        addTearDown(bloc.close);
        bloc.add(const ReceiveLightningStarted());
        await pumpEventQueue();
        bloc.add(ReceiveBitcoinStarted(_testWallet()));
        await pumpEventQueue();
        pending.complete(const Ok(swaps.SwapLimits(min: 2000, max: 10000)));
        await pumpEventQueue();
        expect(bloc.state.type, ReceiveType.bitcoin);
        expect(bloc.state.swapLimits, isNull);
        expect(bloc.state.walletAdmitted, isTrue);
      },
    );

    test(
      'does not load or enforce Boltz limits on the exchange route',
      () async {
        when(() => getSwapRoute.execute())
            .thenAnswer((_) async => SwapRoute.exchange);
        final liquid = _testWallet(
          origin: 'liquid',
          network: LiquidNetwork.mainnet,
        );
        when(() => getWallets.execute(onlyLiquid: true, onlyDefaults: true))
            .thenAnswer((_) async => Ok([liquid]));
        final bloc = buildBloc();
        addTearDown(bloc.close);
        bloc.add(const ReceiveLightningStarted());
        await pumpEventQueue();
        expect(bloc.state.swapRoute, SwapRoute.exchange);
        expect(bloc.state.wallet, liquid);
        expect(bloc.state.walletAdmitted, isTrue);
        expect(bloc.state.swapLimits, isNull);
        verifyNever(
          () => getSwapLimits.execute(isLiquid: any(named: 'isLiquid')),
        );
      },
    );
  });

  group('ReceivePayjoinOriginalTxBroadcasted guard', () {
    test(
      'allows the guarded fallback after a proposal has been sent',
      () async {
        // The session already sent a proposal (proposalPsbt != null).
        final proposedPayjoin = _receiver(
          status: PayjoinStatus.proposed,
          originalTxBytes: Uint8List.fromList([1, 2, 3]),
          proposalPsbt: 'cHNidP9wcm9wb3NhbA==',
        );
        when(
          () => receiveWithPayjoin.execute(
            walletId: any(named: 'walletId'),
            network: any(named: 'network'),
            address: any(named: 'address'),
          ),
        ).thenAnswer((_) async => Ok(proposedPayjoin));
        final completedPayjoin = _receiver(
          status: PayjoinStatus.aborted,
          originalTxBytes: Uint8List.fromList([1, 2, 3]),
          proposalPsbt: 'cHNidP9wcm9wb3NhbA==',
        );
        when(() => broadcastOriginalTransaction.execute(any()))
            .thenAnswer((_) async => Ok(completedPayjoin));

        final bloc = buildBloc();
        addTearDown(bloc.close);

        bloc.add(const ReceiveBitcoinStarted(null));
        await Future<void>.delayed(Duration.zero);
        expect(bloc.state.payjoin, proposedPayjoin);

        bloc.add(const ReceivePayjoinOriginalTxBroadcasted());
        await Future<void>.delayed(Duration.zero);

        verify(() => broadcastOriginalTransaction.execute(proposedPayjoin.id))
            .called(1);
        expect(bloc.state.payjoin, completedPayjoin);
        expect(bloc.state.isBroadcastingOriginalTransaction, isFalse);
      },
    );

    test('broadcasts the original when a request was received but no '
        'proposal went out yet (the legitimate manual fallback)', () async {
      final requestedPayjoin = _receiver(
        status: PayjoinStatus.requested,
        originalTxBytes: Uint8List.fromList([1, 2, 3]),
      );
      when(
        () => receiveWithPayjoin.execute(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
          address: any(named: 'address'),
        ),
      ).thenAnswer((_) async => Ok(requestedPayjoin));
      final completedPayjoin = _receiver(
        status: PayjoinStatus.aborted,
        originalTxBytes: Uint8List.fromList([1, 2, 3]),
      );
      when(() => broadcastOriginalTransaction.execute(any()))
          .thenAnswer((_) async => Ok(completedPayjoin));

      final bloc = buildBloc();
      addTearDown(bloc.close);

      bloc.add(const ReceiveBitcoinStarted(null));
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.payjoin, requestedPayjoin);

      bloc.add(const ReceivePayjoinOriginalTxBroadcasted());
      await Future<void>.delayed(Duration.zero);

      verify(() => broadcastOriginalTransaction.execute(requestedPayjoin.id))
          .called(1);
      expect(bloc.state.payjoin, completedPayjoin);
      expect(bloc.state.isBroadcastingOriginalTransaction, isFalse);
    });

    test('a second tap while the first fallback broadcast is still in flight '
        'does not invoke the broadcast use case again', () async {
      // Two dispatches land before the first attempt resolves: the bloc runs
      //  event handlers concurrently, so both see the same broadcastable
      //  session. What this covers is the consumer only: the use case must
      //  not be invoked a second time while an attempt is pending. The
      //  engine already serializes and revalidates the broadcast itself.
      final requestedPayjoin = _receiver(
        status: PayjoinStatus.requested,
        originalTxBytes: Uint8List.fromList([1, 2, 3]),
      );
      when(
        () => receiveWithPayjoin.execute(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
          address: any(named: 'address'),
        ),
      ).thenAnswer((_) async => Ok(requestedPayjoin));
      final completedPayjoin = _receiver(
        status: PayjoinStatus.aborted,
        originalTxBytes: Uint8List.fromList([1, 2, 3]),
      );
      final inFlight = Completer<Result<PayjoinSession, ReceiveFailure>>();
      when(() => broadcastOriginalTransaction.execute(requestedPayjoin.id))
          .thenAnswer((_) => inFlight.future);

      final bloc = buildBloc();
      addTearDown(bloc.close);

      bloc.add(const ReceiveBitcoinStarted(null));
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.payjoin, requestedPayjoin);

      bloc.add(const ReceivePayjoinOriginalTxBroadcasted());
      bloc.add(const ReceivePayjoinOriginalTxBroadcasted());
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.isBroadcastingOriginalTransaction, isTrue);
      // Resolve the first attempt only once both dispatches have landed: by
      //  then a second use-case call would already have been issued.
      inFlight.complete(Ok(completedPayjoin));
      await pumpEventQueue();

      verify(() => broadcastOriginalTransaction.execute(requestedPayjoin.id))
          .called(1);
      expect(bloc.state.payjoin, completedPayjoin);
      expect(bloc.state.isBroadcastingOriginalTransaction, isFalse);
    });

    test(
      'clears the broadcasting flag and propagates an unexpected error',
      () async {
        final requestedPayjoin = _receiver(
          status: PayjoinStatus.requested,
          originalTxBytes: Uint8List.fromList([1, 2, 3]),
        );
        when(
          () => receiveWithPayjoin.execute(
            walletId: any(named: 'walletId'),
            network: any(named: 'network'),
            address: any(named: 'address'),
          ),
        ).thenAnswer((_) async => Ok(requestedPayjoin));
        final exception = StateError('unexpected broadcast error');
        when(() => broadcastOriginalTransaction.execute(requestedPayjoin.id))
            .thenAnswer((_) async => throw exception);
        final error = Completer<Object>();
        late ReceiveBloc bloc;
        runZonedGuarded(() {
          bloc = buildBloc();
          bloc.add(const ReceiveBitcoinStarted(null));
        }, (caught, stack) => error.complete(caught));
        addTearDown(bloc.close);
        await pumpEventQueue();
        bloc.add(const ReceivePayjoinOriginalTxBroadcasted());
        expect(await error.future, same(exception));
        expect(bloc.state.isBroadcastingOriginalTransaction, isFalse);
      },
    );

    test('allows another attempt after a broadcast failure', () async {
      final requestedPayjoin = _receiver(
        status: PayjoinStatus.requested,
        originalTxBytes: Uint8List.fromList([1, 2, 3]),
      );
      when(
        () => receiveWithPayjoin.execute(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
          address: any(named: 'address'),
        ),
      ).thenAnswer((_) async => Ok(requestedPayjoin));
      final completedPayjoin = _receiver(
        status: PayjoinStatus.aborted,
        originalTxBytes: Uint8List.fromList([1, 2, 3]),
      );
      var attempts = 0;
      when(() => broadcastOriginalTransaction.execute(requestedPayjoin.id))
          .thenAnswer(
            (_) async => ++attempts == 1
                ? const Err(ReceiveBroadcastOriginalTxFailure())
                : Ok(completedPayjoin),
          );
      final bloc = buildBloc();
      addTearDown(bloc.close);
      bloc.add(const ReceiveBitcoinStarted(null));
      await pumpEventQueue();
      bloc.add(const ReceivePayjoinOriginalTxBroadcasted());
      await pumpEventQueue();
      expect(bloc.state.failure, isA<ReceiveBroadcastOriginalTxFailure>());
      expect(bloc.state.isBroadcastingOriginalTransaction, isFalse);
      bloc.add(const ReceivePayjoinOriginalTxBroadcasted());
      await pumpEventQueue();
      verify(() => broadcastOriginalTransaction.execute(requestedPayjoin.id))
          .called(2);
      expect(bloc.state.failure, isNull);
      expect(bloc.state.payjoin, completedPayjoin);
      expect(bloc.state.isBroadcastingOriginalTransaction, isFalse);
    });

    test('waits for the sender after a proposal before offering the '
        'fallback', () async {
      final requestedPayjoin = _receiver(
        status: PayjoinStatus.requested,
        originalTxBytes: Uint8List.fromList([1, 2, 3]),
      );
      when(
        () => receiveWithPayjoin.execute(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
          address: any(named: 'address'),
        ),
      ).thenAnswer((_) async => Ok(requestedPayjoin));
      final proposedPayjoin = _receiver(
        status: PayjoinStatus.proposed,
        originalTxBytes: Uint8List.fromList([1, 2, 3]),
        proposalPsbt: 'cHNidP9wcm9wb3NhbA==',
        fallbackAvailableAt: clock.now().add(const Duration(seconds: 60)),
      );
      when(() => broadcastOriginalTransaction.execute(any()))
          .thenAnswer((_) async => Ok(proposedPayjoin));

      final bloc = buildBloc();
      addTearDown(bloc.close);
      bloc.add(const ReceiveBitcoinStarted(null));
      await Future<void>.delayed(Duration.zero);

      bloc.add(ReceivePayjoinUpdated(proposedPayjoin));
      await Future<void>.delayed(Duration.zero);

      // The sender normally broadcasts the payjoin within seconds.
      expect(bloc.state.isWaitingForPayjoinSender, isTrue);
      expect(bloc.state.canOfferPayjoinFallback, isFalse);
      bloc.add(const ReceivePayjoinOriginalTxBroadcasted());
      await Future<void>.delayed(Duration.zero);
      verifyNever(() => broadcastOriginalTransaction.execute(any()));
    });

    test('reopening a proposed session keeps only its remaining wait', () {
      fakeAsync((async) {
        final session = _receiver(
          status: PayjoinStatus.proposed,
          originalTxBytes: Uint8List.fromList([1, 2, 3]),
          proposalPsbt: 'proposal',
          fallbackAvailableAt: clock.now().add(const Duration(seconds: 20)),
        );
        when(
          () => receiveWithPayjoin.execute(
            walletId: any(named: 'walletId'),
            network: any(named: 'network'),
            address: any(named: 'address'),
          ),
        ).thenAnswer((_) async => Ok(session));
        final bloc = buildBloc();
        bloc.add(const ReceiveBitcoinStarted(null));
        async.flushMicrotasks();
        expect(bloc.state.isWaitingForPayjoinSender, isTrue);
        async.elapse(const Duration(seconds: 19));
        expect(bloc.state.isWaitingForPayjoinSender, isTrue);
        async.elapse(const Duration(seconds: 1));
        async.flushMicrotasks();
        expect(bloc.state.isWaitingForPayjoinSender, isFalse);
        bloc.close();
        async.flushMicrotasks();
      });
    });

    test('the real sender timer expires after 60 seconds', () {
      fakeAsync((async) {
        final bloc = buildBloc();
        bloc.add(const ReceiveBitcoinStarted(null));
        async.flushMicrotasks();
        bloc.add(
          ReceivePayjoinUpdated(
            _receiver(
              status: PayjoinStatus.proposed,
              originalTxBytes: Uint8List.fromList([1, 2, 3]),
              proposalPsbt: 'proposal',
              fallbackAvailableAt: clock.now().add(const Duration(seconds: 60)),
            ),
          ),
        );
        async.flushMicrotasks();
        expect(bloc.state.isWaitingForPayjoinSender, isTrue);
        async.elapse(const Duration(seconds: 59));
        expect(bloc.state.canOfferPayjoinFallback, isFalse);
        async.elapse(const Duration(seconds: 1));
        async.flushMicrotasks();
        expect(bloc.state.isWaitingForPayjoinSender, isFalse);
        expect(bloc.state.canOfferPayjoinFallback, isTrue);
        bloc.close();
        async.flushMicrotasks();
      });
    });

    test('a timer that fires before the wall-clock deadline rearms', () {
      fakeAsync((async) {
        final bloc = buildBloc();
        bloc.add(const ReceiveBitcoinStarted(null));
        async.flushMicrotasks();
        bloc.add(
          ReceivePayjoinUpdated(
            _receiver(
              status: PayjoinStatus.proposed,
              originalTxBytes: Uint8List.fromList([1, 2, 3]),
              proposalPsbt: 'proposal',
              fallbackAvailableAt: clock.now().add(const Duration(seconds: 60)),
            ),
          ),
        );
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 50));
        // The monotonic timer can run ahead of the wall clock.
        bloc.add(const ReceivePayjoinSenderWaitElapsed('pj1'));
        async.flushMicrotasks();
        expect(bloc.state.isWaitingForPayjoinSender, isTrue);
        expect(bloc.state.canOfferPayjoinFallback, isFalse);
        async.elapse(const Duration(seconds: 10));
        async.flushMicrotasks();
        expect(bloc.state.isWaitingForPayjoinSender, isFalse);
        expect(bloc.state.canOfferPayjoinFallback, isTrue);
        bloc.close();
        async.flushMicrotasks();
      });
    });

    for (final resolvedStatus in [
      PayjoinStatus.completed,
      PayjoinStatus.aborted,
    ]) {
      test('resolution to $resolvedStatus cancels the sender timer', () {
        fakeAsync((async) {
          final bloc = buildBloc();
          bloc.add(const ReceiveBitcoinStarted(null));
          async.flushMicrotasks();
          bloc.add(
            ReceivePayjoinUpdated(
              _receiver(
                status: PayjoinStatus.proposed,
                originalTxBytes: Uint8List.fromList([1, 2, 3]),
                proposalPsbt: 'proposal',
                fallbackAvailableAt: clock.now().add(
                  const Duration(seconds: 60),
                ),
              ),
            ),
          );
          async.flushMicrotasks();
          expect(bloc.state.isWaitingForPayjoinSender, isTrue);
          bloc.add(ReceivePayjoinUpdated(_receiver(status: resolvedStatus)));
          async.flushMicrotasks();
          expect(bloc.state.isWaitingForPayjoinSender, isFalse);
          expect(async.nonPeriodicTimerCount, 0);
          bloc.close();
          async.flushMicrotasks();
        });
      });
    }

    test('changing the address clears the wait and cancels its timer', () {
      when(
        () => getReceiveAddress.execute(
          walletId: any(named: 'walletId'),
          generateNew: true,
        ),
      ).thenAnswer((_) async => const Err(ReceiveAddressUnavailableFailure()));
      fakeAsync((async) {
        final bloc = buildBloc();
        bloc.add(const ReceiveBitcoinStarted(null));
        async.flushMicrotasks();
        bloc.add(
          ReceivePayjoinUpdated(
            _receiver(
              status: PayjoinStatus.proposed,
              originalTxBytes: Uint8List.fromList([1, 2, 3]),
              proposalPsbt: 'proposal',
              fallbackAvailableAt: clock.now().add(const Duration(seconds: 60)),
            ),
          ),
        );
        async.flushMicrotasks();
        expect(bloc.state.isWaitingForPayjoinSender, isTrue);
        bloc.add(const ReceiveNewAddressGenerated());
        async.flushMicrotasks();
        expect(bloc.state.isWaitingForPayjoinSender, isFalse);
        expect(async.nonPeriodicTimerCount, 0);
        bloc.close();
        async.flushMicrotasks();
      });
    });

    test(
      'does not surface an error when fallback becomes unavailable',
      () async {
        final proposedPayjoin = _receiver(
          status: PayjoinStatus.proposed,
          originalTxBytes: Uint8List.fromList([1, 2, 3]),
          proposalPsbt: 'cHNidP9wcm9wb3NhbA==',
        );
        when(
          () => receiveWithPayjoin.execute(
            walletId: any(named: 'walletId'),
            network: any(named: 'network'),
            address: any(named: 'address'),
          ),
        ).thenAnswer((_) async => Ok(proposedPayjoin));
        when(() => broadcastOriginalTransaction.execute(proposedPayjoin.id))
            .thenAnswer(
              (_) async =>
                  const Err(ReceiveBroadcastOriginalTxUnavailableFailure()),
            );

        final bloc = buildBloc();
        addTearDown(bloc.close);
        bloc.add(const ReceiveBitcoinStarted(null));
        await Future<void>.delayed(Duration.zero);

        bloc.add(const ReceivePayjoinOriginalTxBroadcasted());
        await Future<void>.delayed(Duration.zero);

        expect(bloc.state.failure, isNull);
        expect(bloc.state.isBroadcastingOriginalTransaction, isFalse);
      },
    );
  });

  // ReceiveState.isPayjoinLoading reads a single flag the bloc sets, rather
  // than re-deriving "will a session ever arrive?" from payjoinGloballyEnabled
  // / signsLocally / hasUtxos / the failure slot. That derivation was the
  // source of three separate "QR stuck loading forever" bugs, each a case it
  // did not enumerate. The invariant now lives here: whatever happens, the
  // bloc must settle the question, so paymentRequest always resolves.
  group('payjoin loading gate always settles', () {
    test('when the user toggles payjoin on and straight back off before the '
        'session is created', () async {
      // restartable() cancels the enable handler mid-flight, dropping the
      // emits that would have settled the flag it had just cleared. The
      // disable handler that replaces it creates no session, so if it only
      // settled alongside tearing one down the QR would never come back.
      final creation =
          Completer<Result<PayjoinReceiverSession, ReceiveFailure>>();
      when(
        () => receiveWithPayjoin.execute(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
          address: any(named: 'address'),
        ),
      ).thenAnswer((_) => creation.future);
      when(() => getPayjoinPolicy.execute()).thenAnswer(
        (_) async => const Ok((enabled: false, minimumAmountSat: 10000)),
      );

      final bloc = buildBloc();
      addTearDown(bloc.close);
      bloc.add(const ReceiveBitcoinStarted(null));
      await pumpEventQueue();
      expect(bloc.state.qrData, isNotEmpty);

      bloc.add(const ReceivePayjoinSettingChanged(true));
      await pumpEventQueue();
      expect(bloc.state.payjoinAttemptSettled, isFalse);

      bloc.add(const ReceivePayjoinSettingChanged(false));
      await pumpEventQueue();

      expect(bloc.state.payjoinAttemptSettled, isTrue);
      expect(bloc.state.isPayjoinLoading, isFalse);
      expect(bloc.state.qrData, isNotEmpty);
    });

    test('when the wallet cannot sign locally', () async {
      when(() => getWallets.execute(onlyBitcoin: true)).thenAnswer(
        (_) async =>
            Ok([_testWallet(origin: 'default-btc', signer: SignerEntity.none)]),
      );

      final bloc = buildBloc();
      addTearDown(bloc.close);
      bloc.add(const ReceiveBitcoinStarted(null));
      await pumpEventQueue();

      expect(bloc.state.payjoinAttemptSettled, isTrue);
      expect(bloc.state.qrData, isNotEmpty);
    });

    test('when there is no bitcoin wallet at all', () async {
      // GetReceiveWalletsUsecase returns Ok([]) for an empty list; .first
      // would throw a StateError with no try/catch left to convert it.
      when(() => getWallets.execute(onlyBitcoin: true))
          .thenAnswer((_) async => const Ok(<ReceiveWallet>[]));

      final bloc = buildBloc(withPresetWallet: false);
      addTearDown(bloc.close);
      bloc.add(const ReceiveBitcoinStarted(null));
      await pumpEventQueue();

      expect(bloc.state.failure, isA<ReceiveAddressUnavailableFailure>());
      expect(bloc.state.payjoinAttemptSettled, isTrue);
    });

    test('when a startup read fails', () async {
      when(
        () => receive.settings(
          mode: any(named: 'mode'),
          selectedNetwork: any(named: 'selectedNetwork'),
        ),
      ).thenAnswer(
        (_) async => const Err(ReceiveUnexpectedFailure('prefs unreadable')),
      );

      final bloc = buildBloc();
      addTearDown(bloc.close);
      bloc.add(const ReceiveBitcoinStarted(null));
      await pumpEventQueue();

      expect(bloc.state.failure, isA<ReceiveUnexpectedFailure>());
      expect(bloc.state.payjoinAttemptSettled, isTrue);
    });

    test('when the address cannot be prepared', () async {
      when(() => getReceiveAddress.execute(walletId: any(named: 'walletId')))
          .thenAnswer(
            (_) async => const Err(
              ReceiveAddressUnavailableFailure('bdk: descriptor error'),
            ),
          );

      final bloc = buildBloc();
      addTearDown(bloc.close);
      bloc.add(const ReceiveBitcoinStarted(null));
      await pumpEventQueue();

      expect(bloc.state.failure, isA<ReceiveAddressUnavailableFailure>());
      expect(bloc.state.payjoinAttemptSettled, isTrue);
    });

    test('when payjoin is disabled globally', () async {
      when(() => getPayjoinPolicy.execute()).thenAnswer(
        (_) async => const Ok((enabled: false, minimumAmountSat: 10000)),
      );

      final bloc = buildBloc();
      addTearDown(bloc.close);

      bloc.add(const ReceiveBitcoinStarted(null));
      await pumpEventQueue();

      expect(bloc.state.payjoinAttemptSettled, isTrue);
      expect(bloc.state.isPayjoinLoading, isFalse);
      expect(bloc.state.qrData, isNotEmpty);
    });

    test('when the wallet has no balance to contribute', () async {
      final bloc = buildBloc(wallet: _testWallet(balanceSat: BigInt.zero));
      addTearDown(bloc.close);

      bloc.add(const ReceiveBitcoinStarted(null));
      await pumpEventQueue();

      expect(bloc.state.payjoinAttemptSettled, isTrue);
      expect(bloc.state.qrData, isNotEmpty);
    });

    test('when the session creation fails', () async {
      when(
        () => receiveWithPayjoin.execute(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
          address: any(named: 'address'),
        ),
      ).thenAnswer(
        (_) async => const Err(ReceivePayjoinUnavailableFailure('relay down')),
      );

      final bloc = buildBloc();
      addTearDown(bloc.close);

      bloc.add(const ReceiveBitcoinStarted(null));
      await pumpEventQueue();

      // The failure is logged, not stored: the receive still works, the
      // address just cannot advertise a pj= endpoint.
      expect(bloc.state.payjoin, isNull);
      expect(bloc.state.failure, isNull);
      expect(bloc.state.payjoinAttemptSettled, isTrue);
      expect(bloc.state.qrData, isNotEmpty);
      expect(
        Uri.parse(bloc.state.qrData).queryParameters,
        isNot(contains('pj')),
      );
    });

    test('and stays open until the decision is actually made', () async {
      // Session creation blocks, so the question is still open — the QR must
      // hold rather than render an address-only URI it would then replace.
      final creation =
          Completer<Result<PayjoinReceiverSession, ReceiveFailure>>();
      when(
        () => receiveWithPayjoin.execute(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
          address: any(named: 'address'),
        ),
      ).thenAnswer((_) => creation.future);

      final bloc = buildBloc();
      addTearDown(bloc.close);

      bloc.add(const ReceiveBitcoinStarted(null));
      await pumpEventQueue();

      expect(bloc.state.payjoinAttemptSettled, isFalse);
      expect(bloc.state.isPayjoinLoading, isTrue);
      expect(bloc.state.qrData, isEmpty);
      // The address itself is available for copying while the QR waits.
      expect(bloc.state.clipboardData, isNotEmpty);

      creation.complete(Ok(_receiver()));
      await pumpEventQueue();

      expect(bloc.state.payjoinAttemptSettled, isTrue);
      expect(bloc.state.qrData, contains('pj='));
    });
  });

  group('failures that must NOT surface, and one that must', () {
    test('an unreadable payjoin policy fails closed and stays silent: the '
        'address still works, so there is nothing to tell the user', () async {
      when(() => getPayjoinPolicy.execute()).thenAnswer(
        (_) async => const Err(
          ReceivePayjoinPolicyUnavailableFailure('settings stream closed'),
        ),
      );

      final bloc = buildBloc();
      addTearDown(bloc.close);
      bloc.add(const ReceiveBitcoinStarted(null));
      await pumpEventQueue();

      expect(bloc.state.failure, isNull);
      expect(bloc.state.payjoinGloballyEnabled, isFalse);
      expect(bloc.state.payjoin, isNull);
      expect(bloc.state.qrData, isNotEmpty);
      expect(bloc.state.qrData, isNot(contains('pj=')));
    });

    test('a failed payjoin session creation stays silent too', () async {
      when(
        () => receiveWithPayjoin.execute(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
          address: any(named: 'address'),
        ),
      ).thenAnswer(
        (_) async => const Err(ReceivePayjoinUnavailableFailure('relay down')),
      );

      final bloc = buildBloc();
      addTearDown(bloc.close);
      bloc.add(const ReceiveBitcoinStarted(null));
      await pumpEventQueue();

      expect(bloc.state.failure, isNull);
      expect(bloc.state.qrData, isNotEmpty);
    });

    test(
      'a failed payjoin session update is dropped, not surfaced: the '
      'session on screen is still valid and the next poll may succeed',
      () async {
        final updates =
            StreamController<Result<PayjoinSession, ReceiveFailure>>();
        addTearDown(updates.close);
        when(
          () => watchPayjoin.execute(
            ids: any(named: 'ids'),
            network: any(named: 'network'),
          ),
        ).thenAnswer((_) => updates.stream);

        final bloc = buildBloc();
        addTearDown(bloc.close);
        bloc.add(const ReceiveBitcoinStarted(null));
        await pumpEventQueue();

        updates.add(const Err(ReceivePayjoinUnavailableFailure('poll failed')));
        await pumpEventQueue();

        expect(bloc.state.failure, isNull);
        expect(bloc.state.payjoin, isNotNull);
      },
    );

    test('a failed order-swap update IS surfaced: it is the swap the user is '
        'waiting on', () async {
      final record = _receiveOrderSwapRecord();
      final updates =
          StreamController<Result<OrderSwapRecord, ReceiveFailure>>();
      addTearDown(updates.close);
      when(
        () => createOrderSwap.execute(
          wallet: any(named: 'wallet'),
          amountSat: 1000,
          note: any(named: 'note'),
        ),
      ).thenAnswer((_) async => Ok(record));
      when(() => watchOrderSwap.execute(record.localId))
          .thenAnswer((_) => updates.stream);

      final bloc = buildBloc(
        wallet: _testWallet(network: LiquidNetwork.testnet),
      );
      addTearDown(bloc.close);
      bloc.add(const ReceiveLightningStarted());
      await pumpEventQueue();
      bloc.add(const ReceiveAmountInputChanged('1000'));
      bloc.add(const ReceiveAmountConfirmed());
      await pumpEventQueue();

      updates.add(const Err(ReceiveNetworkFailure('boltz unreachable')));
      await pumpEventQueue();

      expect(bloc.state.failure, isA<ReceiveNetworkFailure>());
    });

    test(
      'a failed toggle surfaces, because the user just asked for it',
      () async {
        when(
          () => setPayjoinEnabled.execute(
            any(),
            requestConsent: any(named: 'requestConsent'),
          ),
        ).thenAnswer(
          (_) async =>
              const Err(ReceivePayjoinSettingFailure('shared_prefs EACCES')),
        );

        final bloc = buildBloc();
        addTearDown(bloc.close);
        bloc.add(const ReceiveBitcoinStarted(null));
        await pumpEventQueue();

        bloc.add(ReceivePayjoinToggled(true, () async => true));
        await pumpEventQueue();

        expect(bloc.state.failure, isA<ReceivePayjoinSettingFailure>());
      },
    );
  });

  group('payjoin gated on the global setting', () {
    test('does NOT create a payjoin receiver session when payjoin is '
        'disabled globally', () async {
      when(() => getPayjoinPolicy.execute()).thenAnswer(
        (_) async => const Ok((enabled: false, minimumAmountSat: 10000)),
      );

      final bloc = buildBloc();
      addTearDown(bloc.close);

      bloc.add(const ReceiveBitcoinStarted(null));
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.payjoin, isNull);
      expect(bloc.state.payjoinGloballyEnabled, isFalse);
      verifyNever(
        () => receiveWithPayjoin.execute(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
          address: any(named: 'address'),
        ),
      );
    });

    test('creates a payjoin receiver session when payjoin is enabled '
        'globally', () async {
      final createdPayjoin = _receiver();
      when(
        () => receiveWithPayjoin.execute(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
          address: any(named: 'address'),
        ),
      ).thenAnswer((_) async => Ok(createdPayjoin));

      final bloc = buildBloc();
      addTearDown(bloc.close);

      bloc.add(const ReceiveBitcoinStarted(null));
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.payjoin, createdPayjoin);
      expect(bloc.state.payjoinGloballyEnabled, isTrue);
    });

    test(
      'a toggle-off arriving while _onBitcoinStarted\'s session creation '
      'is in flight wins: no payjoin surfaces and no watcher is armed',
      () async {
        // Session creation blocks until we complete it, simulating the
        // directory round trip during which the user flips the setting off.
        final creation =
            Completer<Result<PayjoinReceiverSession, ReceiveFailure>>();
        when(
          () => receiveWithPayjoin.execute(
            walletId: any(named: 'walletId'),
            network: any(named: 'network'),
            address: any(named: 'address'),
          ),
        ).thenAnswer((_) => creation.future);

        final bloc = buildBloc();
        addTearDown(bloc.close);

        bloc.add(const ReceiveBitcoinStarted(null));
        await Future<void>.delayed(Duration.zero);

        // Toggle off mid-flight, then let the stale creation resolve.
        bloc.add(const ReceivePayjoinSettingChanged(false));
        await Future<void>.delayed(Duration.zero);
        creation.complete(Ok(_receiver()));
        await Future<void>.delayed(Duration.zero);

        expect(bloc.state.payjoinGloballyEnabled, isFalse);
        expect(bloc.state.payjoin, isNull);
        verifyNever(
          () => watchPayjoin.execute(
            ids: any(named: 'ids'),
            network: any(named: 'network'),
          ),
        );
      },
    );

    test('does NOT create a payjoin receiver session for a wallet with no '
        'balance at all, even though payjoin is enabled globally — a '
        'payjoin proposal needs at least one UTXO to contribute', () async {
      final bloc = buildBloc(wallet: _testWallet(balanceSat: BigInt.zero));
      addTearDown(bloc.close);

      bloc.add(const ReceiveBitcoinStarted(null));
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.payjoin, isNull);
      expect(bloc.state.payjoinGloballyEnabled, isTrue);
      verifyNever(
        () => receiveWithPayjoin.execute(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
          address: any(named: 'address'),
        ),
      );
    });

    test(
      'DOES create a payjoin receiver session for a wallet with ONLY '
      'unconfirmed balance (balanceSat > 0, confirmedBalanceSat == 0) — '
      'the contribution path draws from listUnspent which includes '
      'unconfirmed outputs, so waiting for a confirmation only delays '
      'payjoin activation on fresh wallets (product decision 2026-07-25)',
      () async {
        final createdPayjoin = _receiver();
        when(
          () => receiveWithPayjoin.execute(
            walletId: any(named: 'walletId'),
            network: any(named: 'network'),
            address: any(named: 'address'),
          ),
        ).thenAnswer((_) async => Ok(createdPayjoin));
        final bloc = buildBloc(
          wallet: _testWallet(
            balanceSat: BigInt.from(50000),
            confirmedBalanceSat: BigInt.zero,
          ),
        );
        addTearDown(bloc.close);

        bloc.add(const ReceiveBitcoinStarted(null));
        await Future<void>.delayed(Duration.zero);

        expect(bloc.state.payjoin, createdPayjoin);
      },
    );
  });

  group('payjoin reacts live to the global setting changing', () {
    test('does not create duplicate sessions when persistence and watcher both emit enable', () async {
      when(() => getPayjoinPolicy.execute()).thenAnswer(
        (_) async => const Ok((enabled: false, minimumAmountSat: 10000)),
      );
      final creations =
          <Completer<Result<PayjoinReceiverSession, ReceiveFailure>>>[];
      when(
        () => receiveWithPayjoin.execute(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
          address: any(named: 'address'),
        ),
      ).thenAnswer((_) {
        final creation =
            Completer<Result<PayjoinReceiverSession, ReceiveFailure>>();
        creations.add(creation);
        return creation.future;
      });

      final bloc = buildBloc();
      addTearDown(bloc.close);

      bloc.add(const ReceiveBitcoinStarted(null));
      await pumpEventQueue();
      expect(bloc.state.payjoin, isNull);

      bloc.add(ReceivePayjoinToggled(true, () async => true));
      await Future<void>.delayed(Duration.zero);
      payjoinEnabledChangeController.add(true);
      await pumpEventQueue();

      expect(creations, hasLength(1));
      creations.single.complete(Ok(_receiver()));
      await pumpEventQueue();

      verify(
        () => watchPayjoin.execute(
          ids: any(named: 'ids'),
          network: any(named: 'network'),
        ),
      ).called(1);
    });

    test('does not create duplicate sessions when watcher emits before persistence', () async {
      when(() => getPayjoinPolicy.execute()).thenAnswer(
        (_) async => const Ok((enabled: false, minimumAmountSat: 10000)),
      );
      final creations =
          <Completer<Result<PayjoinReceiverSession, ReceiveFailure>>>[];
      when(
        () => receiveWithPayjoin.execute(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
          address: any(named: 'address'),
        ),
      ).thenAnswer((_) {
        final creation =
            Completer<Result<PayjoinReceiverSession, ReceiveFailure>>();
        creations.add(creation);
        return creation.future;
      });

      final bloc = buildBloc();
      addTearDown(bloc.close);

      bloc.add(const ReceiveBitcoinStarted(null));
      await pumpEventQueue();
      payjoinEnabledChangeController.add(true);
      await Future<void>.delayed(Duration.zero);
      bloc.add(ReceivePayjoinToggled(true, () async => true));
      await pumpEventQueue();

      expect(creations, hasLength(1));
      creations.single.complete(Ok(_receiver()));
      await pumpEventQueue();
    });

    test('creates a payjoin receiver session as soon as the setting is '
        'flipped on, without needing to leave and re-enter the receive '
        'screen', () async {
      when(() => getPayjoinPolicy.execute()).thenAnswer(
        (_) async => const Ok((enabled: false, minimumAmountSat: 10000)),
      );
      final createdPayjoin = _receiver();
      when(
        () => receiveWithPayjoin.execute(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
          address: any(named: 'address'),
        ),
      ).thenAnswer((_) async => Ok(createdPayjoin));

      final bloc = buildBloc();
      addTearDown(bloc.close);

      bloc.add(const ReceiveBitcoinStarted(null));
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.payjoin, isNull);

      payjoinEnabledChangeController.add(true);
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.payjoinGloballyEnabled, isTrue);
      expect(bloc.state.payjoin, createdPayjoin);
    });

    test('clears an existing payjoin receiver session as soon as the '
        'setting is flipped off', () async {
      final createdPayjoin = _receiver();
      when(
        () => receiveWithPayjoin.execute(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
          address: any(named: 'address'),
        ),
      ).thenAnswer((_) async => Ok(createdPayjoin));

      final bloc = buildBloc();
      addTearDown(bloc.close);

      bloc.add(const ReceiveBitcoinStarted(null));
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.payjoin, createdPayjoin);

      payjoinEnabledChangeController.add(false);
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.payjoinGloballyEnabled, isFalse);
      expect(bloc.state.payjoin, isNull);
    });

    test('does NOT create a session on enable if the wallet still has no '
        'balance', () async {
      when(() => getPayjoinPolicy.execute()).thenAnswer(
        (_) async => const Ok((enabled: false, minimumAmountSat: 10000)),
      );

      final bloc = buildBloc(wallet: _testWallet(balanceSat: BigInt.zero));
      addTearDown(bloc.close);

      bloc.add(const ReceiveBitcoinStarted(null));
      await Future<void>.delayed(Duration.zero);

      payjoinEnabledChangeController.add(true);
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.payjoinGloballyEnabled, isTrue);
      expect(bloc.state.payjoin, isNull);
      verifyNever(
        () => receiveWithPayjoin.execute(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
          address: any(named: 'address'),
        ),
      );
    });
  });

  group('live payjoin minimum', () {
    test(
      'updates the open receive state without recreating its session',
      () async {
        final bloc = buildBloc();
        addTearDown(bloc.close);
        bloc.add(const ReceiveBitcoinStarted(null));
        await Future<void>.delayed(Duration.zero);

        payjoinMinAmountChangeController.add(50000);
        await Future<void>.delayed(Duration.zero);

        expect(bloc.state.payjoinMinAmountSat, 50000);
        verify(
          () => receiveWithPayjoin.execute(
            walletId: any(named: 'walletId'),
            network: any(named: 'network'),
            address: any(named: 'address'),
          ),
        ).called(1);
      },
    );
  });

  group('idle receiver expiry', () {
    test(
      'rotates to a fresh receiver instead of surfacing a payment timeout',
      () async {
        final first = _receiver(id: 'first');
        final second = _receiver(id: 'second');
        final third = _receiver(id: 'third');
        var creations = 0;
        when(
          () => receiveWithPayjoin.execute(
            walletId: any(named: 'walletId'),
            network: any(named: 'network'),
            address: any(named: 'address'),
          ),
        ).thenAnswer((_) async {
          creations++;
          return switch (creations) {
            1 => Ok(first),
            2 => Ok(second),
            _ => Ok(third),
          };
        });
        final bloc = buildBloc();
        addTearDown(bloc.close);
        bloc.add(const ReceiveBitcoinStarted(null));
        await Future<void>.delayed(Duration.zero);
        expect(bloc.state.payjoin?.id, 'first');

        bloc.add(
          ReceivePayjoinUpdated(
            _receiver(id: 'first', status: PayjoinStatus.expired),
          ),
        );
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(bloc.state.payjoin?.id, 'second');
        expect(bloc.state.isPayjoinFlowOwningNavigation, isFalse);

        bloc.add(
          ReceivePayjoinUpdated(
            _receiver(id: 'second', status: PayjoinStatus.expired),
          ),
        );
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(bloc.state.payjoin?.id, 'third');
        expect(creations, 3);
      },
    );
  });

  group('optional receive details', () {
    test('clearing an optional on-chain amount restores null', () async {
      final bloc = buildBloc();
      addTearDown(bloc.close);
      bloc.add(const ReceiveBitcoinStarted(null));
      await Future<void>.delayed(Duration.zero);

      bloc.add(const ReceiveAmountInputChanged('1000'));
      bloc.add(const ReceiveAmountConfirmed());
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.confirmedAmountSat, 1000);

      bloc.add(const ReceiveAmountInputChanged(''));
      bloc.add(const ReceiveAmountConfirmed());
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.confirmedAmountSat, isNull);
    });

    test('clearing a message removes its persisted address label', () async {
      final bloc = buildBloc();
      addTearDown(bloc.close);
      bloc.add(const ReceiveBitcoinStarted(null));
      await Future<void>.delayed(Duration.zero);

      bloc.add(const ReceiveNoteChanged(''));
      bloc.add(const ReceiveNoteSaved());
      await Future<void>.delayed(Duration.zero);

      // An empty note must reach the use-case as an empty note — that is what
      // makes it a delete rather than a store. The trash-vs-store decision
      // itself now lives in the Receive capability and is covered by
      // its own test.
      verify(
        () => receive.saveAddressNote(
          address: 'bc1qtest',
          walletId: any(named: 'walletId'),
          note: '',
        ),
      ).called(1);
    });

    test('a failed note save surfaces a sanitized failure', () async {
      when(
        () => receive.saveAddressNote(
          address: any(named: 'address'),
          walletId: any(named: 'walletId'),
          note: any(named: 'note'),
        ),
      ).thenAnswer(
        (_) async => const Err(
          ReceiveNoteNotSavedFailure('drift: UNIQUE constraint failed'),
        ),
      );

      final bloc = buildBloc();
      addTearDown(bloc.close);
      bloc.add(const ReceiveBitcoinStarted(null));
      await pumpEventQueue();

      bloc.add(const ReceiveNoteChanged('dinner'));
      bloc.add(const ReceiveNoteSaved());
      await pumpEventQueue();

      expect(bloc.state.failure, isA<ReceiveNoteNotSavedFailure>());
    });
  });

  // _onAmountCurrencyChanged had no try/catch before this migration and
  // called two throwing use-cases, so a failed rate fetch escaped the handler
  // as an unhandled bloc error. These pin the Err path that replaced it.
  group('no price', () {
    test('receiving works on, with no fiat value and no failure', () async {
      when(
        () => receive.convertAmount(
          amountSat: any(named: 'amountSat'),
          currencyCode: any(named: 'currencyCode'),
        ),
      ).thenAnswer((_) async => const Err(ReceivePriceUnavailableFailure()));

      final bloc = buildBloc();
      addTearDown(bloc.close);
      bloc.add(const ReceiveBitcoinStarted(null));
      await pumpEventQueue();

      expect(bloc.state.failure, isNull);
      expect(bloc.state.exchangeRate, isNull);
      expect(bloc.state.inputAmountCurrencyCodes, [
        BitcoinUnit.btc.code,
        BitcoinUnit.sats.code,
      ]);
      verify(
        () => watchWalletTransaction.watchWalletTransactionByAddress(
          walletId: any(named: 'walletId'),
          toAddress: any(named: 'toAddress'),
        ),
      ).called(1);
    });
  });

  group('amount currency change', () {
    test('a failed rate fetch surfaces a failure instead of escaping the '
        'handler', () async {
      when(
        () => receive.convertAmount(
          amountSat: any(named: 'amountSat'),
          currencyCode: any(named: 'currencyCode'),
        ),
      ).thenAnswer(
        (_) async => const Err(ReceiveUnexpectedFailure('exchange 503')),
      );

      final bloc = buildBloc();
      addTearDown(bloc.close);
      bloc.add(const ReceiveBitcoinStarted(null));
      await pumpEventQueue();

      bloc.add(const ReceiveAmountCurrencyChanged('USD'));
      await pumpEventQueue();

      expect(bloc.state.failure, isA<ReceiveUnexpectedFailure>());
      // The currency is NOT switched: without a rate the amount field would
      // convert against a stale or zero rate.
      expect(bloc.state.inputAmountCurrencyCode, isNot('USD'));
    });

    test(
      'a fiat amount too large to represent is rejected, not converted',
      () async {
        // A long enough digit string parses to double.infinity, and
        // fiatToSats would reach (infinity * 1e8).round(), which throws
        // UnsupportedError with no try/catch left above it.
        final bloc = buildBloc();
        addTearDown(bloc.close);
        bloc.add(const ReceiveBitcoinStarted(null));
        await pumpEventQueue();

        bloc.add(ReceiveAmountCurrencyChanged('USD'));
        await pumpEventQueue();
        bloc.add(ReceiveAmountInputChanged('9' * 309));
        await pumpEventQueue();

        expect(
          bloc.state.failure,
          isA<ReceiveAmountAboveProtocolLimitFailure>(),
        );
        expect(bloc.state.hasAmountInputFailure, isTrue);
      },
    );

    test('a currency whose price does not come is not taken', () async {
      when(
        () => receive.convertAmount(
          amountSat: any(named: 'amountSat'),
          currencyCode: any(named: 'currencyCode'),
        ),
      ).thenAnswer((_) async => const Err(ReceivePriceUnavailableFailure()));

      final bloc = buildBloc();
      addTearDown(bloc.close);
      bloc.add(const ReceiveBitcoinStarted(null));
      await pumpEventQueue();

      bloc.add(const ReceiveAmountCurrencyChanged('USD'));
      await pumpEventQueue();

      // A fiat amount with no price would request zero sats.
      expect(bloc.state.inputAmountCurrencyCode, isNot('USD'));
    });

    test('switches currency and rate on success', () async {
      when(
        () => receive.convertAmount(
          amountSat: any(named: 'amountSat'),
          currencyCode: any(named: 'currencyCode'),
        ),
      ).thenAnswer((_) async => const Ok(0.5));

      final bloc = buildBloc();
      addTearDown(bloc.close);
      bloc.add(const ReceiveBitcoinStarted(null));
      await pumpEventQueue();

      bloc.add(const ReceiveAmountCurrencyChanged('USD'));
      await pumpEventQueue();

      expect(bloc.state.inputAmountCurrencyCode, 'USD');
      expect(bloc.state.fiatCurrencyCode, 'USD');
      expect(bloc.state.exchangeRate, 0.5);
      expect(bloc.state.failure, isNull);
    });

    test('switching back to a bitcoin unit restores the settings currency, '
        'and a failure there is surfaced too', () async {
      final bloc = buildBloc();
      addTearDown(bloc.close);
      bloc.add(const ReceiveBitcoinStarted(null));
      await pumpEventQueue();

      when(
        () => receive.settings(
          mode: any(named: 'mode'),
          selectedNetwork: any(named: 'selectedNetwork'),
        ),
      ).thenAnswer(
        (_) async => const Err(ReceiveUnexpectedFailure('prefs unreadable')),
      );

      bloc.add(ReceiveAmountCurrencyChanged(BitcoinUnit.sats.code));
      await pumpEventQueue();

      expect(bloc.state.failure, isA<ReceiveUnexpectedFailure>());
    });
  });

  test(
    'an Exchange result retains the message submitted for creation',
    () async {
      final pending = Completer<Result<OrderSwapRecord, ReceiveFailure>>();
      final record = _receiveOrderSwapRecord();
      when(
        () => createOrderSwap.execute(
          wallet: any(named: 'wallet'),
          amountSat: 1000,
          note: 'Original',
        ),
      ).thenAnswer((_) => pending.future);
      when(() => watchOrderSwap.execute(record.localId))
          .thenAnswer((_) => const Stream.empty());
      final bloc = buildBloc(
        wallet: _testWallet(network: LiquidNetwork.testnet),
      );
      addTearDown(bloc.close);
      bloc.add(const ReceiveLightningStarted());
      await pumpEventQueue();
      bloc.add(const ReceiveNoteChanged('Original'));
      bloc.add(const ReceiveAmountInputChanged('1000'));
      bloc.add(const ReceiveAmountConfirmed());
      await pumpEventQueue();
      expect(bloc.state.creatingSwap, isTrue);
      bloc.add(const ReceiveNoteChanged('Later draft'));
      await pumpEventQueue();
      pending.complete(Ok(record));
      await pumpEventQueue();
      expect(bloc.state.note, 'Later draft');
      expect(bloc.state.confirmedNote, 'Original');
    },
  );

  test('ignores an in-flight order swap update after close', () async {
    final record = _receiveOrderSwapRecord();
    final lateStream = _LateOrderSwapStream();
    when(
      () => createOrderSwap.execute(
        wallet: any(named: 'wallet'),
        amountSat: 1000,
        note: any(named: 'note'),
      ),
    ).thenAnswer((_) async => Ok(record));
    when(() => watchOrderSwap.execute(record.localId))
        .thenAnswer((_) => lateStream);
    final bloc = buildBloc(wallet: _testWallet(network: LiquidNetwork.testnet));

    bloc.add(const ReceiveLightningStarted());
    await pumpEventQueue();
    bloc.add(const ReceiveAmountInputChanged('1000'));
    bloc.add(const ReceiveAmountConfirmed());
    await pumpEventQueue();
    await bloc.close();

    expect(() => lateStream.emit(record), returnsNormally);
  });

  test(
    'ignores duplicate Lightning confirmation and permits it after reselection',
    () async {
      final creation = Completer<Result<OrderSwapRecord, ReceiveFailure>>();
      when(
        () => createOrderSwap.execute(
          wallet: any(named: 'wallet'),
          amountSat: 1000,
          note: any(named: 'note'),
        ),
      ).thenAnswer((_) => creation.future);
      final bloc = buildBloc(
        wallet: _testWallet(network: LiquidNetwork.testnet),
      );
      addTearDown(bloc.close);

      bloc.add(const ReceiveLightningStarted());
      await pumpEventQueue();
      bloc.add(const ReceiveAmountInputChanged('1000'));
      bloc.add(const ReceiveAmountConfirmed());
      await pumpEventQueue();
      bloc.add(const ReceiveAmountConfirmed());
      await pumpEventQueue();

      verify(
        () => createOrderSwap.execute(
          wallet: any(named: 'wallet'),
          amountSat: 1000,
          note: any(named: 'note'),
        ),
      ).called(1);
      bloc.add(const ReceiveBitcoinStarted(null));
      await pumpEventQueue();
      bloc.add(const ReceiveLightningStarted());
      await pumpEventQueue();
      creation.complete(const Err(ReceiveSwapUnavailableFailure()));
      await pumpEventQueue();
      expect(bloc.state.creatingSwap, isFalse);
      expect(bloc.state.failure, isNull);
      bloc.add(const ReceiveAmountInputChanged('1000'));
      bloc.add(const ReceiveAmountConfirmed());
      await pumpEventQueue();
      verify(
        () => createOrderSwap.execute(
          wallet: any(named: 'wallet'),
          amountSat: 1000,
          note: any(named: 'note'),
        ),
      ).called(1);
    },
  );

  group('Boltz-first Lightning receive', () {
    late StreamController<Result<swaps.Swap, swaps.SwapsFailure>> swapUpdates;

    setUp(() {
      swapUpdates =
          StreamController<Result<swaps.Swap, swaps.SwapsFailure>>.broadcast();
      when(() => getSwapRoute.execute())
          .thenAnswer((_) async => SwapRoute.boltz);
      when(() => watchSwap.execute(any()))
          .thenAnswer((_) => swapUpdates.stream);
    });

    tearDown(() => swapUpdates.close());

    void stubBoltz(Result<swaps.LnReceiveSwap, swaps.SwapsFailure> result) =>
        when(
          () => createBoltzSwap.execute(
            wallet: any(named: 'wallet'),
            amountSat: any(named: 'amountSat'),
            note: any(named: 'note'),
          ),
        ).thenAnswer((_) async => result);

    Future<ReceiveBloc> confirmLightning({
      ReceiveWallet? wallet,
      String note = '',
    }) async {
      final bloc = buildBloc(
        wallet: wallet ?? _testWallet(network: LiquidNetwork.testnet),
      );
      addTearDown(bloc.close);
      bloc.add(const ReceiveLightningStarted());
      await pumpEventQueue();
      if (note.isNotEmpty) bloc.add(ReceiveNoteChanged(note));
      bloc.add(const ReceiveAmountInputChanged('1000'));
      bloc.add(const ReceiveAmountConfirmed());
      await pumpEventQueue();
      return bloc;
    }

    test(
      'a late draft edit cannot replace the signed invoice message',
      () async {
        final pending =
            Completer<Result<swaps.LnReceiveSwap, swaps.SwapsFailure>>();
        when(
          () => createBoltzSwap.execute(
            wallet: any(named: 'wallet'),
            amountSat: any(named: 'amountSat'),
            note: any(named: 'note'),
          ),
        ).thenAnswer((_) => pending.future);
        final bloc = await confirmLightning(note: 'Original');
        expect(bloc.state.creatingSwap, isTrue);
        bloc.add(const ReceiveNoteChanged('Later draft'));
        await pumpEventQueue();
        pending.complete(Ok(_boltzReceiveSwap()));
        await pumpEventQueue();
        expect(bloc.state.note, 'Later draft');
        expect(bloc.state.confirmedNote, 'Original');
      },
    );

    test('creates the invoice through Boltz and labels the claim address '
        'with the note', () async {
      stubBoltz(Ok(_boltzReceiveSwap()));

      final bloc = await confirmLightning(note: 'coffee');

      expect(bloc.state.lightningSwap?.id, 'boltz-1');
      expect(bloc.state.confirmedAmountSat, 1000);
      expect(bloc.state.creatingSwap, isFalse);
      expect(bloc.state.paymentRequest, 'LNTB10U1BOLTZ');
      verify(
        () => createBoltzSwap.execute(
          wallet: any(named: 'wallet'),
          amountSat: 1000,
          note: 'coffee',
        ),
      ).called(1);
      verify(
        () => receive.saveAddressNote(
          address: 'tlq1-claim',
          walletId: any(named: 'walletId'),
          note: 'coffee',
        ),
      ).called(1);
      verify(
        () => watchWalletTransaction.watchWalletTransactionByAddress(
          walletId: any(named: 'walletId'),
          toAddress: 'tlq1-claim',
        ),
      ).called(1);
      verifyNever(
        () => createOrderSwap.execute(
          wallet: any(named: 'wallet'),
          amountSat: any(named: 'amountSat'),
          note: any(named: 'note'),
        ),
      );
    });

    test('Boltz unreachable surfaces a network failure and never asks the '
        'exchange', () async {
      stubBoltz(
        const Err(
          swaps.SwapsBoltzUnavailableFailure('creation POST timed out'),
        ),
      );

      final bloc = await confirmLightning();

      expect(bloc.state.failure, isA<ReceiveNetworkFailure>());
      expect(bloc.state.creatingSwap, isFalse);
      verifyNever(
        () => createOrderSwap.execute(
          wallet: any(named: 'wallet'),
          amountSat: any(named: 'amountSat'),
          note: any(named: 'note'),
        ),
      );
    });

    test('a Boltz rejection is shown and never asks the exchange', () async {
      stubBoltz(const Err(swaps.SwapsBoltzRejectedFailure('bad invoice')));

      final bloc = await confirmLightning();

      expect(bloc.state.failure, isA<ReceiveSwapUnavailableFailure>());
      verifyNever(
        () => createOrderSwap.execute(
          wallet: any(named: 'wallet'),
          amountSat: any(named: 'amountSat'),
          note: any(named: 'note'),
        ),
      );
    });

    test('a creation Boltz may have accepted buys no exchange order', () async {
      stubBoltz(
        const Err(
          swaps.SwapsBoltzCreationUnconfirmedFailure('quote re-check failed'),
        ),
      );

      final bloc = await confirmLightning();

      expect(bloc.state.failure, isA<ReceiveUnexpectedFailure>());
      expect(bloc.state.creatingSwap, isFalse);
      verifyNever(
        () => createOrderSwap.execute(
          wallet: any(named: 'wallet'),
          amountSat: any(named: 'amountSat'),
          note: any(named: 'note'),
        ),
      );
    });

    test('an amount outside the Boltz limits reports the minimum', () async {
      stubBoltz(
        const Err(
          swaps.SwapsAmountOutOfLimitsFailure(minSat: 2500, maxSat: 2500000),
        ),
      );

      final bloc = await confirmLightning();

      final failure = bloc.state.failure;
      expect(failure, isA<ReceiveAmountOutOfBoundsFailure>());
      failure as ReceiveAmountOutOfBoundsFailure;
      expect(failure.isMinimum, isTrue);
      expect(failure.limitAmountSat, BigInt.from(2500));
    });

    test('an amount outside the Boltz limits buys no exchange order', () async {
      stubBoltz(
        const Err(
          swaps.SwapsAmountOutOfLimitsFailure(minSat: 2500, maxSat: 2500000),
        ),
      );

      final bloc = await confirmLightning();

      expect(bloc.state.failure, isA<ReceiveAmountOutOfBoundsFailure>());
      expect(bloc.state.creatingSwap, isFalse);
      verifyNever(
        () => createOrderSwap.execute(
          wallet: any(named: 'wallet'),
          amountSat: any(named: 'amountSat'),
          note: any(named: 'note'),
        ),
      );
    });

    test('a bitcoin wallet the flow was entered with receives Lightning '
        'on-chain through Boltz', () async {
      final bitcoinWallet = _testWallet(
        origin: 'btc-w',
        network: BitcoinNetwork.testnet,
      );
      stubBoltz(
        Ok(
          _boltzReceiveSwap(
            type: swaps.SwapType.lightningToBitcoin,
            receiveWalletId: bitcoinWallet.id,
          ),
        ),
      );

      final bloc = await confirmLightning(wallet: bitcoinWallet);

      expect(bloc.state.wallet?.id, bitcoinWallet.id);
      expect(bloc.state.isBitcoin, isTrue);
      verifyNever(
        () => getWallets.execute(onlyLiquid: true, onlyDefaults: true),
      );
    });

    test('follows the swap to completion and syncs the wallets', () async {
      stubBoltz(Ok(_boltzReceiveSwap()));
      final bloc = await confirmLightning();

      swapUpdates.add(
        Ok(_boltzReceiveSwap(status: swaps.SwapStatus.claimable)),
      );
      await pumpEventQueue();
      expect(bloc.state.isPaymentInProgress, isTrue);
      expect(bloc.state.isPaymentReceived, isFalse);

      swapUpdates.add(
        Ok(_boltzReceiveSwap(status: swaps.SwapStatus.completed)),
      );
      await pumpEventQueue();
      expect(bloc.state.isPaymentReceived, isTrue);
      expect(lightningRefreshes, 1);
    });

    test('an expired invoice is a terminal failure', () async {
      stubBoltz(Ok(_boltzReceiveSwap()));
      final bloc = await confirmLightning();

      swapUpdates.add(Ok(_boltzReceiveSwap(status: swaps.SwapStatus.expired)));
      await pumpEventQueue();

      expect(bloc.state.hasTerminalLightningSwapFailure, isTrue);
      expect(bloc.state.failure, isA<ReceiveSwapUnavailableFailure>());
    });

    test('ignores updates for another swap', () async {
      stubBoltz(Ok(_boltzReceiveSwap()));
      final bloc = await confirmLightning();

      swapUpdates.add(
        Ok(_boltzReceiveSwap(id: 'other', status: swaps.SwapStatus.completed)),
      );
      await pumpEventQueue();

      expect(bloc.state.lightningSwap?.status, swaps.SwapStatus.pending);
      expect(bloc.state.isPaymentReceived, isFalse);
    });
  });

  test(
    'Liquid new address uses the persistent writer and survives reopen',
    () async {
      final wallet = _testWallet(network: LiquidNetwork.mainnet);
      final next = _testAddress().copyWith(index: 1, address: 'liquid-next');
      var issued = _testAddress();
      when(() => getReceiveAddress.execute(walletId: wallet.id))
          .thenAnswer((_) async => Ok(issued));
      when(
        () => getReceiveAddress.execute(walletId: wallet.id, generateNew: true),
      ).thenAnswer((_) async {
        issued = next;
        return Ok(issued);
      });
      final bloc = buildBloc(wallet: wallet);
      bloc.add(const ReceiveLiquidStarted());
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.liquidAddress, issued);
      bloc.add(const ReceiveNewAddressGenerated());
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.liquidAddress, next);
      verify(
        () => getReceiveAddress.execute(walletId: wallet.id, generateNew: true),
      ).called(1);
      await bloc.close();
      final reopened = buildBloc(wallet: wallet);
      addTearDown(reopened.close);
      reopened.add(const ReceiveLiquidStarted());
      await Future<void>.delayed(Duration.zero);
      expect(reopened.state.liquidAddress, next);
    },
  );

  for (final network in <Network>[
    BitcoinNetwork.mainnet,
    LiquidNetwork.mainnet,
  ]) {
    test(
      '$network retry retains new-address intent and drops duplicates',
      () async {
        final wallet = _testWallet(network: network);
        final old = _testAddress();
        final next = old.copyWith(index: 1, address: 'next-issued');
        final retry = Completer<Result<WalletAddress, ReceiveFailure>>();
        var advances = 0;
        when(() => getReceiveAddress.execute(walletId: wallet.id))
            .thenAnswer((_) async => Ok(old));
        when(
          () =>
              getReceiveAddress.execute(walletId: wallet.id, generateNew: true),
        ).thenAnswer((_) async {
          if (++advances == 1) {
            return const Err(ReceiveAddressUnavailableFailure());
          }
          return retry.future;
        });
        final bloc = buildBloc(wallet: wallet);
        addTearDown(bloc.close);
        final start = wallet.isBitcoin
            ? const ReceiveBitcoinStarted(null)
            : const ReceiveLiquidStarted();
        WalletAddress? address() => wallet.isBitcoin
            ? bloc.state.bitcoinAddress
            : bloc.state.liquidAddress;
        bloc.add(start);
        await pumpEventQueue();
        expect(address(), old);
        bloc.add(const ReceiveNewAddressGenerated());
        await pumpEventQueue();
        expect(bloc.state.failure, isA<ReceiveAddressUnavailableFailure>());
        expect(address(), isNull);
        bloc.add(const ReceiveAddressRetried());
        await pumpEventQueue();
        bloc.add(const ReceiveAddressRetried());
        bloc.add(const ReceiveNewAddressGenerated());
        await pumpEventQueue();
        retry.complete(Ok(next));
        await pumpEventQueue();
        expect(address(), next);
        expect(bloc.state.wallet?.id, wallet.id);
        expect(bloc.state.failure, isNull);
        expect(advances, 2);
        verify(() => getReceiveAddress.execute(walletId: wallet.id)).called(1);
      },
    );

    test('$network initial-open retry reuses the unused address', () async {
      final wallet = _testWallet(network: network);
      var attempts = 0;
      when(() => getReceiveAddress.execute(walletId: wallet.id)).thenAnswer(
        (_) async => ++attempts == 1
            ? const Err(ReceiveAddressUnavailableFailure())
            : Ok(_testAddress()),
      );
      final bloc = buildBloc(wallet: wallet);
      addTearDown(bloc.close);
      final start = wallet.isBitcoin
          ? const ReceiveBitcoinStarted(null)
          : const ReceiveLiquidStarted();
      bloc.add(start);
      await pumpEventQueue();
      expect(bloc.state.failure, isA<ReceiveAddressUnavailableFailure>());
      bloc.add(const ReceiveAddressRetried());
      await pumpEventQueue();
      expect(
        wallet.isBitcoin ? bloc.state.bitcoinAddress : bloc.state.liquidAddress,
        _testAddress(),
      );
      expect(bloc.state.failure, isNull);
      verifyNever(
        () => getReceiveAddress.execute(walletId: wallet.id, generateNew: true),
      );
    });
  }

  test('Retry without an admitted wallet starts discovery again', () async {
    final wallet = _testWallet();
    when(() => getWallets.execute(onlyBitcoin: true))
        .thenAnswer((_) async => const Ok([]));
    final bloc = buildBloc(withPresetWallet: false);
    addTearDown(bloc.close);
    bloc.add(const ReceiveBitcoinStarted(null));
    await pumpEventQueue();
    expect(bloc.state.wallet, isNull);
    expect(bloc.state.walletAdmitted, isFalse);
    expect(bloc.state.failure, isA<ReceiveAddressUnavailableFailure>());
    when(() => getWallets.execute(onlyBitcoin: true))
        .thenAnswer((_) async => Ok([wallet]));
    bloc.add(const ReceiveAddressRetried());
    await pumpEventQueue();
    expect(bloc.state.wallet?.id, wallet.id);
    expect(bloc.state.walletAdmitted, isTrue);
    expect(bloc.state.inputAmount, isEmpty);
  });

  void enterSats(ReceiveBloc bloc, int sats) {
    bloc.add(
      ReceiveAmountEntryChanged(
        sats: BigInt.from(sats),
        currencyCode: 'sats',
        text: '$sats',
        rate: null,
        quotedAt: null,
        isValid: true,
        isEdit: true,
      ),
    );
  }

  test(
    'editing after address failure keeps Retry and updates its URI',
    () async {
      when(() => getPayjoinPolicy.execute()).thenAnswer(
        (_) async => const Ok((enabled: false, minimumAmountSat: 10000)),
      );
      final wallet = _testWallet();
      final address = _testAddress(walletId: wallet.id);
      final firstLookup = Completer<Result<WalletAddress, ReceiveFailure>>();
      const unavailable = ReceiveAddressUnavailableFailure('busy');
      var lookups = 0;
      when(() => getReceiveAddress.execute(walletId: wallet.id)).thenAnswer(
        (_) async => ++lookups == 1 ? firstLookup.future : Ok(address),
      );
      final bloc = buildBloc(wallet: wallet);
      addTearDown(bloc.close);
      bloc.add(ReceiveBitcoinStarted(wallet));
      await pumpEventQueue();
      enterSats(bloc, 321);
      await pumpEventQueue();
      bloc.add(const ReceiveAmountConfirmed());
      await pumpEventQueue();
      firstLookup.complete(const Err(unavailable));
      await pumpEventQueue();
      expect(bloc.state.qrData, isEmpty);
      expect(bloc.state.failure, same(unavailable));

      enterSats(bloc, 654);
      await pumpEventQueue();
      expect(bloc.state.inputAmount, '654');
      expect(bloc.state.failure, same(unavailable));
      expect(bloc.state.hasAmountInputFailure, isFalse);

      enterSats(bloc, 3000000000000000);
      await pumpEventQueue();
      expect(bloc.state.amountEntryValid, isFalse);
      expect(bloc.state.failure, same(unavailable));
      enterSats(bloc, 654);
      await pumpEventQueue();
      bloc.add(const ReceiveAmountConfirmed());
      await pumpEventQueue();
      bloc.add(const ReceiveAddressRetried());
      await pumpEventQueue();
      expect(lookups, 2);
      expect(bloc.state.failure, isNull);
      expect(bloc.state.qrData, 'bitcoin:${address.address}?amount=0.00000654');
      expect(bloc.state.clipboardData, bloc.state.qrData);
    },
  );

  for (final network in <Network>[
    BitcoinNetwork.mainnet,
    LiquidNetwork.mainnet,
  ]) {
    test(
      'Retry keeps an edited message and rejects late labels on $network',
      () async {
        final wallet = _testWallet(origin: 'original', network: network);
        final address = _testAddress(walletId: wallet.id);
        final labelLoad = Completer<Result<String, ReceiveFailure>>();
        when(() => getPayjoinPolicy.execute()).thenAnswer(
          (_) async => const Ok((enabled: false, minimumAmountSat: 10000)),
        );
        var lookups = 0;
        when(() => getReceiveAddress.execute(walletId: wallet.id)).thenAnswer(
          (_) async => ++lookups == 1
              ? const Err(ReceiveAddressUnavailableFailure('busy'))
              : Ok(address),
        );
        when(() => receive.loadAddressNote(address.address))
            .thenAnswer((_) => labelLoad.future);
        final bloc = buildBloc(wallet: wallet);
        addTearDown(() async {
          if (!labelLoad.isCompleted) labelLoad.complete(const Ok('stored'));
          await bloc.close();
        });
        final start = network is BitcoinNetwork
            ? ReceiveBitcoinStarted(wallet)
            : const ReceiveLiquidStarted();
        bloc.add(start);
        await pumpEventQueue();
        expect(bloc.state.failure, isA<ReceiveAddressUnavailableFailure>());
        bloc.emit(bloc.state.copyWith(confirmedNote: 'confirmed snapshot'));
        bloc.add(const ReceiveNoteChanged('draft after failure'));
        await pumpEventQueue();

        bloc.add(const ReceiveAddressRetried());
        await pumpEventQueue();
        final duringRetry = (bloc.state.note, bloc.state.confirmedNote);
        final latest = network is BitcoinNetwork ? 'newer user draft' : '';
        bloc.add(ReceiveNoteChanged(latest));
        await pumpEventQueue();
        labelLoad.complete(const Ok('stored'));
        await pumpEventQueue();
        expect(duringRetry, ('draft after failure', 'confirmed snapshot'));
        expect(bloc.state.note, latest);
        expect(bloc.state.confirmedNote, 'confirmed snapshot');
        expect(
          Uri.parse(bloc.state.paymentRequest).queryParameters['message'],
          isNull,
        );

        // Switching rails starts a fresh request without this wallet's draft.
        if (network is BitcoinNetwork) {
          final liquid = _testWallet(
            origin: 'other',
            network: LiquidNetwork.mainnet,
          );
          when(() => getWallets.execute(onlyLiquid: true, onlyDefaults: true))
              .thenAnswer((_) async => Ok([liquid]));
          when(() => getReceiveAddress.execute(walletId: liquid.id)).thenAnswer(
            (_) async => Ok(
              _testAddress(walletId: liquid.id).copyWith(address: 'lq1other'),
            ),
          );
          bloc.add(const ReceiveLiquidStarted());
        } else {
          final bitcoin = _testWallet(origin: 'other');
          when(() => getReceiveAddress.execute(walletId: bitcoin.id))
              .thenAnswer(
                (_) async => Ok(
                  _testAddress(walletId: bitcoin.id)
                      .copyWith(address: 'bc1qother'),
                ),
              );
          bloc.add(ReceiveBitcoinStarted(bitcoin));
        }
        await pumpEventQueue();
        expect(bloc.state.wallet?.id, 'other');
        expect(bloc.state.note, isEmpty);
        expect(bloc.state.confirmedNote, isEmpty);
      },
    );
  }

  test('fresh Bitcoin draft still hydrates an address label', () async {
    final wallet = _testWallet();
    final address = _testAddress(walletId: wallet.id);
    when(() => getReceiveAddress.execute(walletId: wallet.id))
        .thenAnswer((_) async => Ok(address));
    when(() => receive.loadAddressNote(address.address))
        .thenAnswer((_) async => const Ok('stored'));
    final bloc = buildBloc(wallet: wallet);
    addTearDown(bloc.close);
    bloc.add(ReceiveBitcoinStarted(wallet));
    await pumpEventQueue();
    expect(bloc.state.note, 'stored');
  });

  test('Bitcoin address Retry retains the live 321-sat request', () async {
    when(() => getPayjoinPolicy.execute()).thenAnswer(
      (_) async => const Ok((enabled: false, minimumAmountSat: 10000)),
    );
    final wallet = _testWallet();
    final address = _testAddress(walletId: wallet.id);
    final firstLookup = Completer<Result<WalletAddress, ReceiveFailure>>();
    final retryLookup = Completer<Result<WalletAddress, ReceiveFailure>>();
    var attempts = 0;
    when(() => getReceiveAddress.execute(walletId: wallet.id)).thenAnswer(
      (_) => ++attempts == 1 ? firstLookup.future : retryLookup.future,
    );
    final bloc = buildBloc(wallet: wallet);
    addTearDown(bloc.close);

    bloc.add(ReceiveBitcoinStarted(wallet));
    await pumpEventQueue();
    expect(bloc.state.walletAdmitted, isTrue);
    expect(attempts, 1);
    enterSats(bloc, 321);
    await pumpEventQueue();
    bloc.add(const ReceiveAmountConfirmed());
    await pumpEventQueue();
    firstLookup.complete(const Err(ReceiveAddressUnavailableFailure()));
    await pumpEventQueue();
    expect(bloc.state.failure, isA<ReceiveAddressUnavailableFailure>());
    expect(bloc.state.qrData, isEmpty);
    expect(bloc.state.inputAmount, '321');
    expect(bloc.state.confirmedAmountSat, 321);

    bloc.add(const ReceiveAddressRetried());
    await pumpEventQueue();
    expect(attempts, 2);
    final amountWhileRetrying = bloc.state.inputAmount;
    retryLookup.complete(Ok(address));
    await pumpEventQueue();
    expect(bloc.state.failure, isNull);
    expect(bloc.state.bitcoinAddress, address);
    expect(bloc.state.wallet?.id, wallet.id);
    verifyNever(
      () => getReceiveAddress.execute(walletId: wallet.id, generateNew: true),
    );
    expect(
      (
        duringRetry: amountWhileRetrying,
        afterRetry: bloc.state.inputAmount,
        confirmedSats: bloc.state.confirmedAmountSat,
        qrData: bloc.state.qrData,
      ),
      (
        duringRetry: '321',
        afterRetry: '321',
        confirmedSats: 321,
        qrData: 'bitcoin:${address.address}?amount=0.00000321',
      ),
    );

    bloc.add(ReceiveBitcoinStarted(wallet));
    await pumpEventQueue();
    expect(bloc.state.inputAmount, isEmpty);
    expect(bloc.state.confirmedAmountSat, isNull);
    expect(bloc.state.qrData, address.address);
  });

  test('Retry keeps admission for live edits and their confirmation', () async {
    when(() => getPayjoinPolicy.execute()).thenAnswer(
      (_) async => const Ok((enabled: false, minimumAmountSat: 10000)),
    );
    final wallet = _testWallet();
    final firstLookup = Completer<Result<WalletAddress, ReceiveFailure>>();
    final retryCatalog =
        Completer<Result<List<ReceiveWallet>, ReceiveFailure>>();
    final retryLookup = Completer<Result<WalletAddress, ReceiveFailure>>();
    var catalogCalls = 0;
    var addressCalls = 0;
    when(() => getWallets.execute(onlyBitcoin: true)).thenAnswer(
      (_) async => ++catalogCalls == 1 ? Ok([wallet]) : retryCatalog.future,
    );
    when(() => getReceiveAddress.execute(walletId: wallet.id)).thenAnswer(
      (_) => ++addressCalls == 1 ? firstLookup.future : retryLookup.future,
    );
    final bloc = buildBloc(wallet: wallet);
    addTearDown(() async {
      if (!firstLookup.isCompleted) {
        firstLookup.complete(const Err(ReceiveAddressUnavailableFailure()));
      }
      if (!retryCatalog.isCompleted) retryCatalog.complete(Ok([wallet]));
      if (!retryLookup.isCompleted) {
        retryLookup.complete(const Err(ReceiveAddressUnavailableFailure()));
      }
      await bloc.close();
    });

    bloc.add(ReceiveBitcoinStarted(wallet));
    await pumpEventQueue();
    enterSats(bloc, 321);
    await pumpEventQueue();
    firstLookup.complete(const Err(ReceiveAddressUnavailableFailure()));
    await pumpEventQueue();
    bloc.add(const ReceiveAddressRetried());
    await pumpEventQueue();
    expect(catalogCalls, 2);
    expect(addressCalls, 1);
    expect(bloc.state.walletAdmitted, isTrue);
    expect(bloc.state.inputAmount, '321');

    enterSats(bloc, 654);
    await pumpEventQueue();
    expect(bloc.state.inputAmount, '654');
    expect(bloc.state.confirmedAmountSat, isNull);
    // The live amount widget dispatches this event after its debounce.
    bloc.add(const ReceiveAmountConfirmed());
    await pumpEventQueue();
    expect(bloc.state.confirmedAmountSat, 654);
    retryCatalog.complete(Ok([wallet]));
    await pumpEventQueue();
    retryLookup.complete(Ok(_testAddress(walletId: wallet.id)));
    await pumpEventQueue();
    expect(bloc.state.inputAmount, '654');
    expect(bloc.state.qrData, 'bitcoin:bc1qtest?amount=0.00000654');
  });

  test(
    'late Bitcoin Retry cannot restore a draft after a wallet change',
    () async {
      final wallet = _testWallet();
      final next = _testWallet(origin: 'next');
      final address = _testAddress(walletId: wallet.id);
      final nextAddress = _testAddress(walletId: next.id)
          .copyWith(address: 'bc1qnext');
      when(() => getPayjoinPolicy.execute()).thenAnswer(
        (_) async => const Ok((enabled: false, minimumAmountSat: 10000)),
      );
      final pendingError = Completer<Result<WalletAddress, ReceiveFailure>>();
      final retryLookup = Completer<Result<WalletAddress, ReceiveFailure>>();
      var attempts = 0;
      when(() => getReceiveAddress.execute(walletId: wallet.id)).thenAnswer(
        (_) => ++attempts == 1 ? pendingError.future : retryLookup.future,
      );
      when(() => getReceiveAddress.execute(walletId: next.id))
          .thenAnswer((_) async => Ok(nextAddress));
      final bloc = buildBloc(wallet: wallet);
      addTearDown(bloc.close);
      bloc.add(ReceiveBitcoinStarted(wallet));
      await pumpEventQueue();
      enterSats(bloc, 321);
      await pumpEventQueue();
      bloc.add(const ReceiveAmountConfirmed());
      await pumpEventQueue();
      pendingError.complete(const Err(ReceiveAddressUnavailableFailure()));
      await pumpEventQueue();
      bloc.add(const ReceiveAddressRetried());
      await pumpEventQueue();
      expect(bloc.state.inputAmount, '321');
      bloc.add(ReceiveBitcoinStarted(next));
      await pumpEventQueue();
      retryLookup.complete(Ok(address));
      await pumpEventQueue();
      expect(bloc.state.wallet?.id, next.id);
      expect(bloc.state.bitcoinAddress, nextAddress);
      expect(bloc.state.inputAmount, isEmpty);
      expect(bloc.state.confirmedAmountSat, isNull);
      expect(bloc.state.qrData, nextAddress.address);
    },
  );

  test(
    'switching Liquid wallet hides the previous address before lookup',
    () async {
      final first = _testWallet(
        origin: 'first',
        network: LiquidNetwork.mainnet,
      );
      final next = _testWallet(origin: 'next', network: LiquidNetwork.mainnet);
      final oldAddress = _testAddress(walletId: first.id)
          .copyWith(address: 'lq1old');
      final nextAddress = _testAddress(walletId: next.id)
          .copyWith(address: 'lq1next');
      final nextLookup = Completer<Result<WalletAddress, ReceiveFailure>>();
      const unavailable = ReceiveAddressUnavailableFailure('busy');
      when(() => getWallets.execute(onlyLiquid: true, onlyDefaults: true))
          .thenAnswer((_) async => Ok([first]));
      when(() => getReceiveAddress.execute(walletId: first.id))
          .thenAnswer((_) async => Ok(oldAddress));
      when(() => getReceiveAddress.execute(walletId: next.id))
          .thenAnswer((_) => nextLookup.future);
      final bloc = buildBloc(withPresetWallet: false);
      addTearDown(() async {
        if (!nextLookup.isCompleted) {
          nextLookup.complete(const Err(unavailable));
        }
        await bloc.close();
      });
      bloc.add(const ReceiveLiquidStarted());
      await pumpEventQueue();
      expect(bloc.state.qrData, oldAddress.address);
      expect(bloc.state.clipboardData, oldAddress.address);

      when(() => getWallets.execute(onlyLiquid: true, onlyDefaults: true))
          .thenAnswer((_) async => Ok([next]));
      final emissions = <ReceiveState>[];
      final subscription = bloc.stream.listen(emissions.add);
      addTearDown(subscription.cancel);
      bloc.add(const ReceiveLiquidStarted());
      await pumpEventQueue();
      expect(bloc.state.wallet?.id, next.id);
      expect(bloc.state.walletAdmitted, isTrue);
      final waiting = bloc.state;
      nextLookup.complete(const Err(unavailable));
      await pumpEventQueue();
      final failed = bloc.state;
      expect(failed.failure, same(unavailable));
      for (final state in [waiting, failed]) {
        expect(state.liquidAddress, isNull);
        expect(state.qrData, isEmpty);
        expect(state.clipboardData, isEmpty);
        expect(state.addressOrInvoiceOnly, isEmpty);
      }
      for (final state in emissions.where(
        (state) => state.wallet?.id == next.id,
      )) {
        expect(state.liquidAddress, isNull);
        expect(state.clipboardData, isEmpty);
      }

      when(() => getReceiveAddress.execute(walletId: next.id))
          .thenAnswer((_) async => Ok(nextAddress));
      bloc.add(const ReceiveAddressRetried());
      await pumpEventQueue();
      expect(bloc.state.qrData, nextAddress.address);
      expect(bloc.state.clipboardData, nextAddress.address);
    },
  );

  for (final sameWallet in [true, false]) {
    test('Liquid address Retry with same wallet=$sameWallet', () async {
      final wallet = _testWallet(network: LiquidNetwork.mainnet);
      final next = sameWallet
          ? wallet
          : _testWallet(origin: 'next', network: LiquidNetwork.mainnet);
      final firstLookup = Completer<Result<WalletAddress, ReceiveFailure>>();
      final address = _testAddress(walletId: next.id)
          .copyWith(address: 'liquid-fixture');
      var catalogCalls = 0;
      var addressCalls = 0;
      when(() => getWallets.execute(onlyLiquid: true, onlyDefaults: true))
          .thenAnswer((_) async => Ok([++catalogCalls == 1 ? wallet : next]));
      when(() => getReceiveAddress.execute(walletId: wallet.id)).thenAnswer(
        (_) async => ++addressCalls == 1 ? firstLookup.future : Ok(address),
      );
      if (!sameWallet) {
        when(() => getReceiveAddress.execute(walletId: next.id))
            .thenAnswer((_) async => Ok(address));
      }
      final bloc = buildBloc(withPresetWallet: false);
      addTearDown(bloc.close);
      final receivedStates = <ReceiveState>[];
      final subscription = bloc.stream.listen(receivedStates.add);
      addTearDown(subscription.cancel);
      bloc.add(const ReceiveLiquidStarted());
      await pumpEventQueue();
      enterSats(bloc, 321);
      await pumpEventQueue();
      bloc.add(const ReceiveAmountConfirmed());
      await pumpEventQueue();
      bloc.add(
        ReceiveAmountEntryChanged(
          sats: BigInt.from(321),
          currencyCode: 'sats',
          text: '321',
          rate: null,
          quotedAt: null,
          isValid: false,
          isEdit: true,
        ),
      );
      await pumpEventQueue();
      firstLookup.complete(const Err(ReceiveAddressUnavailableFailure()));
      await pumpEventQueue();
      bloc.emit(bloc.state.copyWith(confirmedNote: 'old confirmed'));
      bloc.add(const ReceiveNoteChanged('old draft'));
      await pumpEventQueue();
      final draft = bloc.state;
      expect(draft.confirmedAmountSat, 321);
      expect(draft.amountEntryValid, isFalse);
      receivedStates.clear();

      bloc.add(const ReceiveAddressRetried());
      await pumpEventQueue();
      final admitted = receivedStates.where(
        (state) => state.walletAdmitted && state.wallet?.id == next.id,
      );
      expect(admitted, isNotEmpty);
      for (final state in admitted) {
        expect(state.inputAmount, sameWallet ? '321' : '');
        expect(
          state.amountConversion,
          sameWallet ? draft.amountConversion : null,
        );
        expect(state.confirmedAmountSat, sameWallet ? 321 : null);
        expect(
          state.confirmedConversion,
          sameWallet ? draft.confirmedConversion : null,
        );
        expect(state.amountEntryValid, !sameWallet);
        expect(state.note, sameWallet ? 'old draft' : '');
        expect(state.confirmedNote, sameWallet ? 'old confirmed' : '');
      }
      final qrData = bloc.state.qrData;
      expect(bloc.state.liquidAddress, address);
      if (sameWallet) {
        expect(Uri.parse(qrData).queryParameters['amount'], '0.00000321');
      } else {
        expect(qrData, address.address);
      }
    });
  }

  for (final network in <Network>[
    BitcoinNetwork.mainnet,
    LiquidNetwork.mainnet,
  ]) {
    for (final succeeds in [true, false]) {
      test(
        '$network navigation while advance pending success=$succeeds',
        () async {
          final wallet = _testWallet(network: network);
          final destination = _testWallet(
            origin: 'destination',
            network: wallet.isBitcoin
                ? LiquidNetwork.mainnet
                : BitcoinNetwork.mainnet,
          );
          final pending = Completer<Result<WalletAddress, ReceiveFailure>>();
          when(() => getWallets.execute(onlyLiquid: true, onlyDefaults: true))
              .thenAnswer((_) async => Ok([destination]));
          when(() => getWallets.execute(onlyBitcoin: true))
              .thenAnswer((_) async => Ok([destination]));
          when(
            () => getReceiveAddress.execute(
              walletId: wallet.id,
              generateNew: true,
            ),
          ).thenAnswer((_) => pending.future);
          final bloc = buildBloc(wallet: wallet);
          addTearDown(bloc.close);
          bloc.add(
            wallet.isBitcoin
                ? const ReceiveBitcoinStarted(null)
                : const ReceiveLiquidStarted(),
          );
          await pumpEventQueue();
          bloc.add(const ReceiveNewAddressGenerated());
          await pumpEventQueue();
          bloc.add(
            wallet.isBitcoin
                ? const ReceiveLiquidStarted()
                : const ReceiveBitcoinStarted(null),
          );
          await pumpEventQueue();
          expect(bloc.state.wallet?.id, destination.id);
          expect(
            bloc.state.type,
            wallet.isBitcoin ? ReceiveType.liquid : ReceiveType.bitcoin,
          );
          final afterNavigation = bloc.state;
          pending.complete(
            succeeds
                ? Ok(_testAddress().copyWith(index: 1, address: 'late-issued'))
                : const Err(ReceiveAddressUnavailableFailure()),
          );
          await pumpEventQueue();
          expect(bloc.state, afterNavigation);
        },
      );
    }
  }

  test('wallet navigation retains current payjoin subscription', () async {
    final walletA = _testWallet(origin: 'wallet-a');
    final walletB = _testWallet(origin: 'wallet-b');
    final pending = Completer<Result<PayjoinReceiverSession, ReceiveFailure>>();
    final bUpdates =
        StreamController<Result<PayjoinSession, ReceiveFailure>>.broadcast();
    final bSession = _receiver(id: 'pj-b', walletId: walletB.id);
    var advances = 0;
    when(
      () => getReceiveAddress.execute(walletId: walletA.id, generateNew: true),
    ).thenAnswer(
      (_) async => ++advances == 1
          ? const Err(ReceiveAddressUnavailableFailure())
          : Ok(_testAddress().copyWith(index: 1, address: 'new-a')),
    );
    when(
      () => receiveWithPayjoin.execute(
        walletId: walletA.id,
        network: any(named: 'network'),
        address: 'new-a',
      ),
    ).thenAnswer((_) => pending.future);
    when(
      () => receiveWithPayjoin.execute(
        walletId: walletB.id,
        network: any(named: 'network'),
        address: any(named: 'address'),
      ),
    ).thenAnswer((_) async => Ok(bSession));
    when(
      () =>
          watchPayjoin.execute(ids: ['pj-b'], network: BitcoinNetwork.mainnet),
    ).thenAnswer((_) => bUpdates.stream);
    final bloc = buildBloc(withPresetWallet: false);
    addTearDown(() async {
      await bloc.close();
      await bUpdates.close();
    });
    bloc.add(ReceiveBitcoinStarted(walletA));
    await pumpEventQueue();
    bloc.add(const ReceiveNewAddressGenerated());
    await pumpEventQueue();
    expect(bloc.state.failure, isA<ReceiveAddressUnavailableFailure>());
    bloc.add(ReceiveBitcoinStarted(walletA));
    await pumpEventQueue();
    expect(advances, 2);
    bloc.add(ReceiveBitcoinStarted(walletB));
    await pumpEventQueue();
    expect(bloc.state.wallet?.id, walletB.id);
    expect(bloc.state.payjoin?.id, 'pj-b');
    expect(bUpdates.hasListener, isTrue);
    pending.complete(Ok(_receiver(id: 'late-pj-a', walletId: walletA.id)));
    await pumpEventQueue();
    expect(bloc.state.wallet?.id, walletB.id);
    expect(bloc.state.payjoin?.id, 'pj-b');
    final bUpdate = _receiver(
      id: 'pj-b',
      walletId: walletB.id,
      status: PayjoinStatus.proposed,
    );
    bUpdates.add(Ok(bUpdate));
    await pumpEventQueue();
    expect(bloc.state.payjoin?.status, PayjoinStatus.proposed);
    expect(bUpdates.hasListener, isTrue);
  });

  group('preselected-wallet network guard', () {
    // The preselected wallet survives tab switches (the shell's bloc is
    // created once), so a receive entered from a liquid wallet must not
    // carry that wallet into the bitcoin flow — its balance would drive the
    // payjoin gates and its id the generated address.
    test('a liquid preselected wallet never becomes the bitcoin flow wallet '
        '— the default bitcoin wallet is used instead', () async {
      final liquidWallet = _testWallet(
        origin: 'liquid-w',
        network: LiquidNetwork.mainnet,
        balanceSat: BigInt.from(900000),
      );
      final bloc = buildBloc(wallet: liquidWallet);
      addTearDown(bloc.close);

      bloc.add(const ReceiveBitcoinStarted(null));
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.wallet?.id, 'default-btc');
      expect(bloc.state.wallet?.isBitcoin, isTrue);
    });

    test('payjoin gates read the bitcoin wallet balance, not the funded '
        'liquid wallet the flow was entered with', () async {
      when(() => getWallets.execute(onlyBitcoin: true)).thenAnswer(
        (_) async =>
            Ok([_testWallet(origin: 'default-btc', balanceSat: BigInt.zero)]),
      );
      final liquidWallet = _testWallet(
        origin: 'liquid-w',
        network: LiquidNetwork.mainnet,
        balanceSat: BigInt.from(900000),
      );
      final bloc = buildBloc(wallet: liquidWallet);
      addTearDown(bloc.close);

      bloc.add(const ReceiveBitcoinStarted(null));
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.hasUtxos, isFalse);
      expect(bloc.state.isPayjoinToggleable, isFalse);
    });
  });

  group('payjoin badge toggle (ReceivePayjoinToggled)', () {
    test('persists the new value to the global setting', () async {
      final bloc = buildBloc();
      addTearDown(bloc.close);

      bloc.add(const ReceiveBitcoinStarted(null));
      await Future<void>.delayed(Duration.zero);

      bloc.add(ReceivePayjoinToggled(false, () async => true));
      await Future<void>.delayed(Duration.zero);

      verify(
        () => setPayjoinEnabled.execute(
          false,
          requestConsent: any(named: 'requestConsent'),
        ),
      ).called(1);
    });

    test('updates the QR immediately when disabling payjoin without a watcher event', () async {
      when(
        () => setPayjoinEnabled.execute(
          false,
          requestConsent: any(named: 'requestConsent'),
        ),
      ).thenAnswer((_) async => const Ok<bool, ReceiveFailure>(false));

      final cancel = Completer<void>();
      addTearDown(() {
        if (!cancel.isCompleted) cancel.complete();
      });
      when(
        () => watchPayjoin.execute(
          ids: any(named: 'ids'),
          network: any(named: 'network'),
        ),
      ).thenAnswer((_) => _ControlledCancelPayjoinStream(cancel.future));

      final bloc = buildBloc();
      addTearDown(bloc.close);

      bloc.add(const ReceiveBitcoinStarted(null));
      await pumpEventQueue();
      expect(bloc.state.qrData, contains('pj='));

      bloc.add(ReceivePayjoinToggled(false, () async => true));
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state.payjoinGloballyEnabled, isFalse);
      expect(bloc.state.payjoin, isNull);
      expect(
        Uri.parse(bloc.state.qrData).queryParameters,
        isNot(contains('pj')),
      );

      cancel.complete();
    });

    test(
      'drops repeated toggles while consent and persistence are in flight',
      () async {
        final pending = Completer<Result<bool, ReceiveFailure>>();
        when(
          () => setPayjoinEnabled.execute(
            any(),
            requestConsent: any(named: 'requestConsent'),
          ),
        ).thenAnswer((_) => pending.future);
        final bloc = buildBloc();
        addTearDown(bloc.close);

        bloc.add(ReceivePayjoinToggled(true, () async => true));
        await Future<void>.delayed(Duration.zero);
        bloc.add(ReceivePayjoinToggled(false, () async => true));
        await Future<void>.delayed(Duration.zero);

        verify(
          () => setPayjoinEnabled.execute(
            true,
            requestConsent: any(named: 'requestConsent'),
          ),
        ).called(1);
        verifyNever(
          () => setPayjoinEnabled.execute(
            false,
            requestConsent: any(named: 'requestConsent'),
          ),
        );

        pending.complete(const Ok<bool, ReceiveFailure>(true));
        await Future<void>.delayed(Duration.zero);
      },
    );

    test('isPayjoinToggleable is true for a funded, locally-signing bitcoin '
        'wallet and false for an empty one', () async {
      final funded = buildBloc();
      addTearDown(funded.close);
      funded.add(const ReceiveBitcoinStarted(null));
      await Future<void>.delayed(Duration.zero);
      expect(funded.state.isPayjoinToggleable, isTrue);

      final empty = buildBloc(wallet: _testWallet(balanceSat: BigInt.zero));
      addTearDown(empty.close);
      empty.add(const ReceiveBitcoinStarted(null));
      await Future<void>.delayed(Duration.zero);
      expect(empty.state.isPayjoinToggleable, isFalse);
    });
  });
  for (final queued in [false, true]) {
    test(
      'wallet switch rejects a previous-wallet poll completion (queued=$queued)',
      () async {
        final walletA = _testWallet(origin: 'wallet-a');
        final walletB = _testWallet(origin: 'wallet-b');
        final aTransactions = StreamController<WalletTransaction>.broadcast(
          sync: true,
        );
        final bPayjoin =
            Completer<Result<PayjoinReceiverSession, ReceiveFailure>>();
        when(() => getWallets.execute(onlyBitcoin: true))
            .thenAnswer((_) async => Ok([walletA, walletB]));
        when(
          () => watchWalletTransaction.watchWalletTransactionByAddress(
            walletId: walletA.id,
            toAddress: any(named: 'toAddress'),
          ),
        ).thenAnswer((_) => aTransactions.stream);
        when(
          () => receiveWithPayjoin.execute(
            walletId: walletB.id,
            network: any(named: 'network'),
            address: any(named: 'address'),
          ),
        ).thenAnswer((_) => bPayjoin.future);
        final bloc = buildBloc(withPresetWallet: false);
        addTearDown(() async {
          if (!bPayjoin.isCompleted) {
            bPayjoin.complete(Ok(_receiver(id: 'pj-b', walletId: walletB.id)));
          }
          await pumpEventQueue();
          await bloc.close();
          await aTransactions.close();
        });

        // Home -> Receive loads both wallets, allowing the actual dropdown change.
        bloc.add(const ReceiveBitcoinStarted(null));
        await pumpEventQueue();
        expect(bloc.state.wallets, hasLength(2));
        expect(bloc.state.wallet?.id, walletA.id);
        expect(aTransactions.hasListener, isTrue);
        expect(bloc.state.tx, isNull);

        final payment = WalletTransaction(
          walletId: walletA.id,
          network: walletA.network,
          direction: WalletTransactionDirection.incoming,
          status: WalletTransactionStatus.pending,
          txId: 'payment-for-a',
          amountSat: 1000,
          feeSat: 0,
          vsize: 100,
          inputs: const [],
          outputs: const [],
          isRbf: false,
        );

        // A's periodic native poll is already running when the dropdown selects B.
        // Native work finishes normally after the screen epoch changes; B's funded
        // Payjoin setup is still awaiting its ordinary asynchronous network result.
        bloc.add(ReceiveBitcoinStarted(walletB));
        if (queued) aTransactions.add(payment);
        await pumpEventQueue();
        expect(bloc.state.wallet?.id, walletB.id);
        expect(bloc.state.type, ReceiveType.bitcoin);
        expect(bloc.state.payjoinAttemptSettled, isFalse);
        verify(
          () => receiveWithPayjoin.execute(
            walletId: walletB.id,
            network: any(named: 'network'),
            address: any(named: 'address'),
          ),
        ).called(1);

        // Also exercise a completion arriving after the selection was processed.
        if (!queued) aTransactions.add(payment);
        await pumpEventQueue();
        expect(bloc.state.wallet?.id, walletB.id);
        expect(
          bloc.state.tx,
          isNull,
          reason:
              'A must not trigger payment navigation using selected wallet B',
        );
        bloc.add(ReceiveBitcoinStarted(walletA));
        await pumpEventQueue();
        bPayjoin.complete(Ok(_receiver(id: 'pj-b', walletId: walletB.id)));
        await pumpEventQueue();
        expect(bloc.state.wallet?.id, walletA.id);
        verifyNever(
          () => watchWalletTransaction.watchWalletTransactionByAddress(
            walletId: walletB.id,
            toAddress: any(named: 'toAddress'),
          ),
        );
        aTransactions.add(payment);
        await pumpEventQueue();
        expect(bloc.state.tx, payment);
      },
    );
  }
  for (final beforeObservation in [false, true]) {
    test(
      'reads persisted payment with real watcher (beforeObservation=$beforeObservation)',
      () async {
        final wallet = _testWallet();
        final address = _testAddress(walletId: wallet.id);
        final revisions = StreamController<WalletRevision>.broadcast();
        final facade = walletHistoryEvents(revisions.stream);
        final transactions = _MockTransactions();
        final price = Completer<Result<double, ReceiveFailure>>();
        final payment = WalletTransaction(
          walletId: wallet.id,
          network: wallet.network,
          direction: WalletTransactionDirection.incoming,
          status: WalletTransactionStatus.confirmed,
          txId: 'confirmed-during-receive-preparation',
          amountSat: 1000,
          feeSat: 0,
          vsize: 100,
          inputs: const [],
          outputs: const [],
          isRbf: false,
        );
        var persistedPayments = beforeObservation
            ? [payment]
            : <WalletTransaction>[];
        var reads = 0;
        when(
          () => transactions.getWalletTransactions(
            walletId: wallet.id,
            toAddress: address.address,
          ),
        ).thenAnswer((_) async {
          reads++;
          return Ok(persistedPayments);
        });
        final observation = WatchWalletTransactionByAddressUsecase(
          walletTransactionRepository: transactions,
          walletFacade: facade,
        );
        when(() => getReceiveAddress.execute(walletId: wallet.id))
            .thenAnswer((_) async => Ok(address));
        when(() => getPayjoinPolicy.execute()).thenAnswer(
          (_) async => const Ok((enabled: false, minimumAmountSat: 10000)),
        );
        when(() => receive.convertAmount()).thenAnswer((_) => price.future);
        final capability = _MockWatchWalletTransactionByAddressUsecase();
        when(
          () => capability.watchWalletTransactionByAddress(
            walletId: wallet.id,
            toAddress: address.address,
          ),
        ).thenAnswer(
          (_) => observation.execute(
            walletId: wallet.id,
            toAddress: address.address,
          ),
        );
        final bloc = buildBloc(wallet: wallet, observation: capability);
        addTearDown(() async {
          if (!price.isCompleted) price.complete(const Ok(1.0));
          await pumpEventQueue();
          await bloc.close();
          await revisions.close();
        });
        WalletRevision revision(int number) => testRevision(
          key: WalletKey(id: wallet.id, network: BitcoinNetwork.mainnet),
          generation: 1,
          revision: number,
        );

        bloc.add(ReceiveBitcoinStarted(wallet));
        await pumpEventQueue();
        expect(bloc.state.bitcoinAddress, address);
        expect(bloc.state.qrData, isNotEmpty);
        expect(bloc.state.payjoinAttemptSettled, isTrue);

        persistedPayments = [payment];
        revisions.add(revision(2));
        await pumpEventQueue();
        price.complete(const Ok(1.0));
        await pumpEventQueue();
        expect(revisions.hasListener, isTrue);

        await pumpEventQueue();
        final paymentAfterQuietPoll = bloc.state.tx;
        final readsAfterQuietPoll = reads;

        revisions.add(revision(4));
        await pumpEventQueue();
        expect(bloc.state.tx, payment);
        expect(reads, greaterThan(0));
        expect(
          paymentAfterQuietPoll,
          payment,
          reason:
              'A confirmed payment persisted during Receive setup must be observed even when subsequent polls are unchanged; reads=$readsAfterQuietPoll',
        );
      },
    );
  }
  for (final cancel in [false, true]) {
    test(
      'real watcher coalesces in-flight revisions (cancel=$cancel)',
      () async {
        final revisions = StreamController<WalletRevision>.broadcast();
        final transactions = _MockTransactions();
        final first =
            Completer<Result<List<WalletTransaction>, TransactionFailure>>();
        final payment = WalletTransaction(
          walletId: 'w1',
          network: BitcoinNetwork.mainnet,
          direction: WalletTransactionDirection.incoming,
          status: WalletTransactionStatus.confirmed,
          txId: 'payment',
          amountSat: 1000,
          feeSat: 0,
          vsize: 100,
          inputs: const [],
          outputs: const [],
          isRbf: false,
        );
        var reads = 0;
        when(
          () => transactions.getWalletTransactions(
            walletId: 'w1',
            toAddress: 'current',
          ),
        ).thenAnswer((_) {
          expect(revisions.hasListener, isTrue);
          reads++;
          return reads == 1 ? first.future : Future.value(Ok([payment]));
        });
        final received = <WalletTransaction>[];
        final subscription = WatchWalletTransactionByAddressUsecase(
          walletTransactionRepository: transactions,
          walletFacade: walletHistoryEvents(revisions.stream),
        ).execute(walletId: 'w1', toAddress: 'current').listen(received.add);
        await pumpEventQueue();
        expect(reads, 1);
        for (var number = 1; number <= 3; number++) {
          revisions.add(
            testRevision(
              key: WalletKey(id: 'w1', network: BitcoinNetwork.mainnet),
              generation: 1,
              revision: number,
            ),
          );
        }
        await pumpEventQueue();
        expect(reads, 1);
        if (cancel) await subscription.cancel();
        first.complete(const Ok([]));
        await pumpEventQueue();
        expect(reads, cancel ? 1 : 2);
        expect(received, cancel ? isEmpty : [payment]);
        await subscription.cancel();
        await revisions.close();
      },
    );
  }
  for (final liquid in [false, true]) {
    test(
      'reveal outcome gates initial and new-address sync (liquid=$liquid)',
      () {
        fakeAsync((async) {
          final wallet = _testWallet(
            network: liquid ? LiquidNetwork.mainnet : BitcoinNetwork.mainnet,
          );
          final initial = Completer<Result<WalletAddress, ReceiveFailure>>();
          final next = Completer<Result<WalletAddress, ReceiveFailure>>();
          final label = Completer<Result<String, ReceiveFailure>>();
          when(() => getReceiveAddress.execute(walletId: wallet.id))
              .thenAnswer((_) => initial.future);
          when(
            () => getReceiveAddress.execute(
              walletId: wallet.id,
              generateNew: true,
            ),
          ).thenAnswer((_) => next.future);
          when(() => receive.loadAddressNote(any()))
              .thenAnswer((_) => label.future);
          when(() => getPayjoinPolicy.execute()).thenAnswer(
            (_) async => const Ok((enabled: false, minimumAmountSat: 10000)),
          );
          final bloc = buildBloc(wallet: wallet);
          bloc.add(
            liquid
                ? const ReceiveLiquidStarted()
                : ReceiveBitcoinStarted(wallet),
          );
          async.flushMicrotasks();
          expect(bloc.state.revealedAddressGeneration, isNull);
          async.elapse(const Duration(minutes: 1));
          expect(bloc.state.revealedAddressGeneration, isNull);
          final address = _testAddress(walletId: wallet.id);
          initial.complete(Ok(address));
          async.flushMicrotasks();
          final firstGeneration = bloc.state.revealedAddressGeneration;
          expect(
            firstGeneration,
            isNotNull,
          ); // No dependency on labels or prices.
          label.complete(const Ok(''));
          async.flushMicrotasks();
          bloc.add(const ReceiveNewAddressGenerated());
          async.flushMicrotasks();
          expect(bloc.state.revealedAddressGeneration, isNull);
          async.elapse(const Duration(minutes: 1));
          expect(bloc.state.revealedAddressGeneration, isNull);
          next.complete(
            Ok(address.copyWith(index: 1, address: 'next-address')),
          );
          async.flushMicrotasks();
          expect(bloc.state.revealedAddressGeneration, isNotNull);
          expect(bloc.state.revealedAddressGeneration, isNot(firstGeneration));
          if (liquid) {
            // Re-entering Liquid reuses its committed address, without becoming stuck.
            bloc.add(const ReceiveLiquidStarted());
            async.flushMicrotasks();
            expect(bloc.state.revealedAddressGeneration, isNotNull);
            verify(() => getReceiveAddress.execute(walletId: wallet.id))
                .called(1);
          }
          unawaited(bloc.close());
          async.flushMicrotasks();
        });
      },
    );
  }

  group('receive address labels', () {
    test('load with the address, then add and remove one at a time', () async {
      final wallet = _testWallet();
      final address = _testAddress(walletId: wallet.id);
      when(() => getPayjoinPolicy.execute()).thenAnswer(
        (_) async => const Ok((enabled: false, minimumAmountSat: 10000)),
      );
      when(() => getReceiveAddress.execute(walletId: wallet.id))
          .thenAnswer((_) async => Ok(address));
      var stored = ['Rent'];
      when(() => receive.addressLabels(address.address))
          .thenAnswer((_) async => Ok([...stored]));
      when(
        () => receive.addAddressLabel(
          address: address.address,
          walletId: wallet.id,
          label: 'Savings',
        ),
      ).thenAnswer((_) async {
        stored = [...stored, 'Savings'];
        return const Ok(null);
      });
      when(
        () =>
            receive.removeAddressLabel(address: address.address, label: 'Rent'),
      ).thenAnswer((_) async => const Err(ReceiveNoteNotSavedFailure()));
      final bloc = buildBloc(wallet: wallet);
      addTearDown(bloc.close);

      bloc.add(ReceiveBitcoinStarted(wallet));
      await pumpEventQueue();
      expect(bloc.state.addressLabels, ['Rent']);

      final added = Completer<bool>();
      bloc.add(ReceiveAddressLabelAdded('Savings', added.complete));
      expect(await added.future, isTrue);
      expect(bloc.state.addressLabels, ['Rent', 'Savings']);

      final removed = Completer<bool>();
      bloc.add(ReceiveAddressLabelRemoved('Rent', removed.complete));
      expect(await removed.future, isFalse);
      expect(bloc.state.addressLabels, ['Rent', 'Savings']);
      expect(
        Uri.parse(bloc.state.paymentRequest).queryParameters['message'],
        isNull,
      );
    });
  });
}

OrderSwapRecord _receiveOrderSwapRecord() => OrderSwapRecord(
  localId: 'local-1',
  purpose: OrderSwapPurpose.receiveLightning,
  network: LiquidNetwork.testnet,
  inNetwork: OrderSwapNetwork.lightning,
  outNetwork: OrderSwapNetwork.liquid,
  isInAmountFixed: true,
  requestedAmountSat: BigInt.from(1000),
  destinationWalletId: 'w1',
  destination: 'tlq1destination',
  fallback: 'tlq1destination',
  order: OrderSwap(
    orderId: 'order-1',
    orderNumber: 1,
    inNetwork: OrderSwapNetwork.lightning,
    outNetwork: OrderSwapNetwork.liquid,
    payinAmountSat: BigInt.from(1000),
    payoutAmountSat: BigInt.from(900),
    payinCurrency: 'BTCLN',
    payoutCurrency: 'LBTC',
    payinMethod: 'Lightning',
    payoutMethod: 'Liquid',
    orderType: 'Swap',
    orderStatus: 'In_pending',
    payinStatus: 'Awaiting payment',
    payoutStatus: 'Not started',
    messageCode: 'PAYMENT_NOT_DETECTED',
    lightningInvoice: 'lntb-invoice',
    liquidAddress: 'tlq1destination',
    createdAt: DateTime.utc(2026),
    confirmationDeadline: DateTime.utc(2026, 1, 1, 0, 5),
  ),
  createdAt: DateTime.utc(2026),
  localStatus: OrderSwapLocalStatus.awaitingUserConfirmation,
);

class _ReceiveAddressView extends Mock implements AddressView {}

class _NoSettlement implements WatchReceiveSettlementUsecase {
  @override
  Stream<WalletTransaction> execute({
    required String walletId,
    required String txId,
  }) => const Stream.empty();
}

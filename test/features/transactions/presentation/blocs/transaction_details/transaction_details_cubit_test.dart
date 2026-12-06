import 'package:swaps/order_swaps.dart';
import 'package:secrets/testing.dart';
import 'package:secrets/secrets.dart';
import 'package:primitives/primitives.dart';

import 'dart:async';

import 'package:exchange/exchange.dart';
import 'package:transactions/testing.dart';
import 'package:labels/labels.dart';
import 'package:swaps/swaps.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:bull_payjoin/bull_payjoin.dart';

class _MockGetTransactionWalletUsecase extends Mock
    implements GetTransactionWalletUsecase {}

class _MockGetTransactionsByTxIdUsecase extends Mock
    implements GetTransactionsByTxIdUsecase {}

class _MockGetWalletTransactionUsecase extends Mock
    implements GetWalletTransactionUsecase {}

class _MockWatchWalletTransactionByTxIdUsecase extends Mock
    implements WatchWalletTransactionByTxIdUsecase {}

class _MockGetTransactionSwapUsecase extends Mock
    implements GetTransactionSwapUsecase {}

class _MockGetPayjoinByIdUsecase extends Mock
    implements GetPayjoinByIdUsecase {}

class _MockGetPayjoinByTxIdUsecase extends Mock
    implements GetPayjoinByTxIdUsecase {}

class _MockGetTransactionOrderUsecase extends Mock
    implements GetTransactionOrderUsecase {}

class _MockWatchTransactionSwapUsecase extends Mock
    implements WatchTransactionSwapUsecase {}

class _MockWatchPayjoinUsecase extends Mock implements WatchPayjoinUsecase {}

class _MockSaveTransactionNoteUsecase extends Mock
    implements SaveTransactionNoteUsecase {}

class _MockDeleteTransactionNoteUsecase extends Mock
    implements DeleteTransactionNoteUsecase {}

class _MockGetTransactionNoteSuggestionsUsecase extends Mock
    implements GetTransactionNoteSuggestionsUsecase {}

class _MockBroadcastOriginalTransactionUsecase extends Mock
    implements BroadcastOriginalTransactionUsecase {}

class _MockGetTransactionOrderSwapUsecase extends Mock
    implements GetTransactionOrderSwapUsecase {}

class _MockWatchTransactionOrderSwapUsecase extends Mock
    implements WatchTransactionOrderSwapUsecase {}

class _MockRetrySwapUsecase extends Mock implements RetrySwapUsecase {}

class _MockRetryPayjoinProposalUsecase extends Mock
    implements RetryPayjoinProposalUsecase {}

class _MockGetPayjoinReceiveMinimumUsecase extends Mock
    implements GetPayjoinReceiveMinimumUsecase {}

WalletRegistration _testWallet({String origin = 'w1'}) =>
    walletRegistrationForTesting(
      id: origin,
      network: BitcoinNetwork.mainnet,
      signer: WalletSigner.local,
    );

WalletTransaction _walletTx({
  required String txId,
  String walletId = 'w1',
  Network network = BitcoinNetwork.mainnet,
  WalletTransactionDirection direction = WalletTransactionDirection.outgoing,
  int amountSat = 50000,
  List<Label> labels = const [],
}) => WalletTransaction(
  walletId: walletId,
  network: network,
  direction: direction,
  status: WalletTransactionStatus.pending,
  txId: txId,
  amountSat: amountSat,
  feeSat: 500,
  vsize: 150,
  inputs: const [],
  outputs: const [],
  labels: labels,
  isRbf: false,
);

PayjoinSenderSession _sender({
  required PayjoinStatus status,
  String? txId,
  String? proposalPsbt,
  PayjoinSpendBlockedFailure? spendFailure,
  DateTime? createdAt,
  DateTime? expiresAt,
}) => PayjoinSenderSession(
  status: status,
  uri: 'bitcoin:tb1qsender?pj=https://payjo.in',
  network: BitcoinNetwork.testnet,
  walletId: 'w1',
  originalTransactionId: 'sender-orig-txid',
  amount: Sats.fromInt(50000),
  createdAt: createdAt ?? DateTime(2026),
  expiresAt: expiresAt ?? DateTime(2026).add(const Duration(minutes: 1)),
  transactionId: txId,
  hasProposal: proposalPsbt != null,
  spendFailure: spendFailure,
);

PayjoinReceiverSession _receiver({
  PayjoinStatus status = PayjoinStatus.requested,
  String? txId,
  bool hasProposal = false,
}) => PayjoinReceiverSession(
  status: status,
  id: 'receiver-session',
  network: BitcoinNetwork.testnet,
  walletId: 'w1',
  payjoinUri: 'bitcoin:tb1qreceiver?pj=https://payjo.in/receiver-session',
  createdAt: DateTime(2026),
  expiresAt: DateTime(2026).add(const Duration(minutes: 1)),
  originalTransactionId: 'receiver-orig-txid',
  hasOriginalTransaction: true,
  transactionId: txId,
  hasProposal: hasProposal,
);

void main() {
  late _MockGetTransactionWalletUsecase getWallet;
  late _MockGetTransactionsByTxIdUsecase getTransactionsByTxId;
  late _MockGetWalletTransactionUsecase getWalletTransaction;
  late _MockGetPayjoinByIdUsecase getPayjoinById;
  late _MockGetPayjoinByTxIdUsecase getPayjoinByTxId;
  late _MockWatchPayjoinUsecase watchPayjoin;
  late _MockWatchWalletTransactionByTxIdUsecase watchWalletTransactionByTxId;
  late _MockBroadcastOriginalTransactionUsecase broadcastOriginalTransaction;
  late _MockGetTransactionOrderSwapUsecase getTransactionOrderSwap;
  late _MockWatchTransactionOrderSwapUsecase watchTransactionOrderSwap;
  late _MockGetTransactionOrderUsecase getOrder;
  late _MockRetrySwapUsecase retrySwap;
  late _MockRetryPayjoinProposalUsecase retryPayjoinProposal;
  late _MockGetPayjoinReceiveMinimumUsecase getPayjoinReceiveMinimum;

  TransactionDetailsCubit buildCubit({
    GetTransactionSwapUsecase? getTransactionSwapUsecase,
    WatchTransactionSwapUsecase? watchTransactionSwapUsecase,
  }) => TransactionDetailsCubit(
    getTransactionWalletUsecase: getWallet,
    getTransactionsByTxIdUsecase: getTransactionsByTxId,
    getWalletTransactionUsecase: getWalletTransaction,
    getTransactionOrderSwapUsecase: getTransactionOrderSwap,
    watchWalletTransactionByTxIdUsecase: watchWalletTransactionByTxId,
    getTransactionSwapUsecase:
        getTransactionSwapUsecase ?? _MockGetTransactionSwapUsecase(),
    getPayjoinByIdUsecase: getPayjoinById,
    getPayjoinByTxIdUsecase: getPayjoinByTxId,
    getTransactionOrderUsecase: getOrder,
    watchTransactionSwapUsecase:
        watchTransactionSwapUsecase ?? _MockWatchTransactionSwapUsecase(),
    watchPayjoinUsecase: watchPayjoin,
    watchTransactionOrderSwapUsecase: watchTransactionOrderSwap,
    saveTransactionNoteUsecase: _MockSaveTransactionNoteUsecase(),
    deleteTransactionNoteUsecase: _MockDeleteTransactionNoteUsecase(),
    getTransactionNoteSuggestionsUsecase:
        _MockGetTransactionNoteSuggestionsUsecase(),
    broadcastOriginalTransactionUsecase: broadcastOriginalTransaction,
    retryPayjoinProposalUsecase: retryPayjoinProposal,
    getPayjoinReceiveMinimumUsecase: getPayjoinReceiveMinimum,
    retrySwapUsecase: retrySwap,
  );

  setUpAll(() {
    registerFallbackValue(_sender(status: PayjoinStatus.requested));
  });

  setUp(() {
    getWallet = _MockGetTransactionWalletUsecase();
    getTransactionsByTxId = _MockGetTransactionsByTxIdUsecase();
    getWalletTransaction = _MockGetWalletTransactionUsecase();
    getPayjoinById = _MockGetPayjoinByIdUsecase();
    getPayjoinByTxId = _MockGetPayjoinByTxIdUsecase();
    watchPayjoin = _MockWatchPayjoinUsecase();
    watchWalletTransactionByTxId = _MockWatchWalletTransactionByTxIdUsecase();
    broadcastOriginalTransaction = _MockBroadcastOriginalTransactionUsecase();
    getTransactionOrderSwap = _MockGetTransactionOrderSwapUsecase();
    watchTransactionOrderSwap = _MockWatchTransactionOrderSwapUsecase();
    getOrder = _MockGetTransactionOrderUsecase();
    retrySwap = _MockRetrySwapUsecase();
    retryPayjoinProposal = _MockRetryPayjoinProposalUsecase();
    getPayjoinReceiveMinimum = _MockGetPayjoinReceiveMinimumUsecase();

    when(() => broadcastOriginalTransaction.canExecute(any())).thenAnswer((
      invocation,
    ) async {
      final payjoin = invocation.positionalArguments.single as PayjoinSession;
      return Ok(payjoin.canManuallyBroadcastOriginal);
    });

    when(() => getWallet.execute(any(), sync: any(named: 'sync'))).thenAnswer(
      (_) async => Ok<WalletRegistration?, TransactionFailure>(_testWallet()),
    );
    // By default the forced sync'd lookup finds nothing — individual tests
    // override it to simulate the broadcast becoming visible on demand. The
    // usecase returns a Result now, so the "nothing" case is Ok(null).
    when(
      () => getWalletTransaction.execute(
        txId: any(named: 'txId'),
        walletId: any(named: 'walletId'),
        sync: any(named: 'sync'),
      ),
    ).thenAnswer(
      (_) async => const Ok<WalletTransaction?, TransactionFailure>(null),
    );
    when(
      () => watchPayjoin.execute(
        ids: any(named: 'ids'),
        network: any(named: 'network'),
      ),
    ).thenAnswer((_) => const Stream.empty());
    // Left unstubbed, mocktail would return null and the cubit's
    // `await ...execute()` would throw inside the fire-and-forget read.
    when(() => getPayjoinReceiveMinimum.execute())
        .thenAnswer((_) async => null);
    // _loadDetailsByPayjoinId always arms a watcher for both payjoin.txId
    // (when set) and payjoin.originalTxId (always set on our fixtures) —
    // an unstubbed call here throws synchronously (mocktail returns null,
    // and .listen() on null throws), silently short-circuiting
    // _loadDetailsByPayjoinId's try/catch before state.transaction is ever
    // populated, which would make every guard test a false positive (the
    // guard never actually runs because state.payjoin stayed null).
    when(
      () => watchWalletTransactionByTxId.execute(
        txId: any(named: 'txId'),
        walletId: any(named: 'walletId'),
      ),
    ).thenAnswer((_) => const Stream.empty());
    when(() => watchTransactionOrderSwap.execute(any()))
        .thenAnswer((_) => const Stream.empty());
    // The aggregate lookup returns a Result, so "nothing found" is Ok([]) and
    // no longer an unstubbed throw the cubit used to swallow. Tests that care
    // about what it finds override this.
    when(() => getTransactionsByTxId.execute(any())).thenAnswer(
      (_) async => const Ok<List<Transaction>, TransactionFailure>([]),
    );
  });

  test('a stale wallet lookup cannot overwrite a newer observation', () async {
    final first = Completer<Result<List<Transaction>, TransactionFailure>>();
    final old = Transaction(
      walletTransaction: _walletTx(txId: 'tx', amountSat: 1),
    );
    final current = Transaction(
      walletTransaction: _walletTx(txId: 'tx', amountSat: 2),
    );
    var calls = 0;
    when(() => getTransactionsByTxId.execute('tx')).thenAnswer((_) {
      calls++;
      return calls == 1 ? first.future : Future.value(Ok([current]));
    });
    final cubit = buildCubit();
    addTearDown(cubit.close);
    final initial = cubit.initByWalletTxId('tx', walletId: 'w1');
    await pumpEventQueue();
    await cubit.refresh();
    first.complete(Ok([old]));
    await initial;
    expect(cubit.state.walletTransaction?.amountSat, 2);
  });

  test(
    'an empty Regtest lookup can later resolve the wallet transaction',
    () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      await cubit.initByWalletTxId('tx', walletId: 'w1');
      expect(cubit.state.failure, isA<TransactionNotFoundFailure>());
      final transaction = Transaction(
        walletTransaction: _walletTx(
          txId: 'tx',
          network: BitcoinNetwork.regtest,
        ),
      );
      when(() => getTransactionsByTxId.execute('tx')).thenAnswer(
        (_) async => Ok<List<Transaction>, TransactionFailure>([transaction]),
      );
      await cubit.refresh();
      expect(cubit.state.transaction, transaction);
      expect(cubit.state.failure, isNull);
    },
  );

  test(
    'loads the destination wallet transaction for a Lightning receive',
    () async {
      final orderSwap = _receiveOrderSwap();
      final walletTransaction = _walletTx(
        txId: 'liquid-payout-txid',
        walletId: 'liquid-wallet',
        network: LiquidNetwork.mainnet,
        direction: WalletTransactionDirection.incoming,
        amountSat: 19800,
        labels: [
          Label.tx(id: 1, transactionId: 'liquid-payout-txid', label: 'coffee'),
        ],
      );
      when(() => getTransactionOrderSwap.execute(orderSwap.localId)).thenAnswer(
        (_) async => Ok<OrderSwapRecord, TransactionFailure>(orderSwap),
      );
      when(
        () => getWalletTransaction.execute(
          txId: 'liquid-payout-txid',
          walletId: 'liquid-wallet',
          sync: false,
        ),
      ).thenAnswer(
        (_) async =>
            Ok<WalletTransaction?, TransactionFailure>(walletTransaction),
      );
      when(() => getWallet.execute('liquid-wallet', sync: false)).thenAnswer(
        (_) async => Ok<WalletRegistration?, TransactionFailure>(
          _testWallet(origin: 'liquid-wallet'),
        ),
      );

      final cubit = buildCubit();
      addTearDown(cubit.close);
      await cubit.initByOrderSwapLocalId(orderSwap.localId);

      expect(cubit.state.transaction?.orderSwap, orderSwap);
      expect(cubit.state.wallet?.id, 'liquid-wallet');
      expect(cubit.state.transaction?.walletTransaction, walletTransaction);
      expect(cubit.state.transaction?.txId, 'liquid-payout-txid');
      expect(cubit.state.transaction?.labels?.single.label, 'coffee');
      expect(
        cubit.state.transaction?.orderSwapDestinationAddress,
        'liquid-address',
      );
      expect(cubit.state.getAmountReceived(), 19800);
    },
  );

  test(
    'loads both wallets before exposing internal transfer details',
    () async {
      final sourceWallet =
          Completer<Result<WalletRegistration?, TransactionFailure>>();
      final destinationWallet =
          Completer<Result<WalletRegistration?, TransactionFailure>>();
      final walletTransaction =
          Completer<Result<WalletTransaction?, TransactionFailure>>();
      final orderSwap = OrderSwapRecord(
        localId: 'transfer-local',
        purpose: OrderSwapPurpose.transfer,
        network: BitcoinNetwork.mainnet,
        inNetwork: OrderSwapNetwork.bitcoin,
        outNetwork: OrderSwapNetwork.liquid,
        isInAmountFixed: true,
        requestedAmountSat: BigInt.from(20000),
        sourceWalletId: 'source-wallet',
        destinationWalletId: 'destination-wallet',
        destination: 'liquid-address',
        fallback: 'bitcoin-address',
        localPayinTransactionId: 'bitcoin-payin-txid',
        order: OrderSwap(
          orderId: 'transfer-order',
          orderNumber: 2,
          inNetwork: OrderSwapNetwork.bitcoin,
          outNetwork: OrderSwapNetwork.liquid,
          payinAmountSat: BigInt.from(20000),
          payoutAmountSat: BigInt.from(19800),
          payinCurrency: 'BTC',
          payoutCurrency: 'LBTC',
          payinMethod: 'Bitcoin',
          payoutMethod: 'Liquid',
          orderType: 'Swap',
          orderStatus: 'Pending',
          payinStatus: 'Pending',
          payoutStatus: 'Pending',
          messageCode: 'PENDING',
          createdAt: DateTime.utc(2026),
          confirmationDeadline: DateTime.utc(2026, 1, 1, 0, 5),
        ),
        createdAt: DateTime.utc(2026),
        localStatus: OrderSwapLocalStatus.awaitingUserConfirmation,
      );
      when(() => getTransactionOrderSwap.execute(orderSwap.localId)).thenAnswer(
        (_) async => Ok<OrderSwapRecord, TransactionFailure>(orderSwap),
      );
      when(() => getWallet.execute('source-wallet', sync: false))
          .thenAnswer((_) => sourceWallet.future);
      when(() => getWallet.execute('destination-wallet', sync: false))
          .thenAnswer((_) => destinationWallet.future);
      when(
        () => getWalletTransaction.execute(
          txId: any(named: 'txId'),
          walletId: 'source-wallet',
          sync: false,
        ),
      ).thenAnswer((_) => walletTransaction.future);

      final cubit = buildCubit();
      addTearDown(cubit.close);
      final load = cubit.initByOrderSwapLocalId(orderSwap.localId);
      await pumpEventQueue();

      verify(() => getWallet.execute('source-wallet', sync: false)).called(1);
      verify(() => getWallet.execute('destination-wallet', sync: false))
          .called(1);
      verify(
        () => getWalletTransaction.execute(
          txId: any(named: 'txId'),
          walletId: 'source-wallet',
          sync: false,
        ),
      ).called(1);
      expect(cubit.state.isLoading, isTrue);

      sourceWallet.complete(Ok(_testWallet(origin: 'source-wallet')));
      destinationWallet.complete(Ok(_testWallet(origin: 'destination-wallet')));
      walletTransaction.complete(
        Ok(_walletTx(txId: orderSwap.canonicalWalletTransactionId!)),
      );
      await load;

      expect(cubit.state.wallet?.id, 'source-wallet');
      expect(cubit.state.counterpartWallet?.id, 'destination-wallet');
      expect(cubit.state.transaction?.orderSwap, orderSwap);
      expect(cubit.state.walletTransaction, isNotNull);
      expect(cubit.state.isLoading, isFalse);
    },
  );

  test('a watcher failure after load keeps the transaction on screen', () async {
    final initial = _receiveOrderSwap();
    final updates =
        StreamController<
          Result<OrderSwapRecord, TransactionFailure>
        >.broadcast();
    addTearDown(updates.close);
    when(
      () => getTransactionOrderSwap.execute(initial.localId),
    ).thenAnswer((_) async => Ok<OrderSwapRecord, TransactionFailure>(initial));
    when(
      () => getWalletTransaction.execute(
        txId: initial.canonicalWalletTransactionId!,
        walletId: initial.canonicalWalletId!,
        sync: false,
      ),
    ).thenAnswer(
      (_) async => const Ok<WalletTransaction?, TransactionFailure>(null),
    );
    when(() => watchTransactionOrderSwap.execute(initial.localId))
        .thenAnswer((_) => updates.stream);

    final cubit = buildCubit();
    addTearDown(cubit.close);
    await cubit.initByOrderSwapLocalId(initial.localId);
    expect(cubit.state.transaction?.orderSwap, initial);

    updates.add(
      const Err(TransactionUnexpectedFailure('watch order swap failed')),
    );
    await pumpEventQueue();

    // Nothing renders state.failure once a transaction is shown, so storing it
    // would be a silent failure; the data already shown stays instead.
    expect(cubit.state.transaction?.orderSwap, initial);
    expect(cubit.state.failure, isNull);
    expect(cubit.state.hasLoadError, isFalse);
  });

  test('order swap updates preserve the initial detail row data', () async {
    final initial = _receiveOrderSwap();
    final walletTransaction = _walletTx(
      txId: initial.canonicalWalletTransactionId!,
      walletId: initial.canonicalWalletId!,
      network: LiquidNetwork.mainnet,
      direction: WalletTransactionDirection.incoming,
      labels: [
        Label.tx(
          id: 1,
          transactionId: initial.canonicalWalletTransactionId!,
          label: 'coffee',
        ),
      ],
    );
    final updates = StreamController<OrderSwapRecord>.broadcast();
    addTearDown(updates.close);
    when(
      () => getTransactionOrderSwap.execute(initial.localId),
    ).thenAnswer((_) async => Ok<OrderSwapRecord, TransactionFailure>(initial));
    when(
      () => getWalletTransaction.execute(
        txId: initial.canonicalWalletTransactionId!,
        walletId: initial.canonicalWalletId!,
        sync: false,
      ),
    ).thenAnswer(
      (_) async =>
          Ok<WalletTransaction?, TransactionFailure>(walletTransaction),
    );
    when(() => watchTransactionOrderSwap.execute(initial.localId)).thenAnswer(
      (_) => updates.stream.map(Ok<OrderSwapRecord, TransactionFailure>.new),
    );

    final cubit = buildCubit();
    addTearDown(cubit.close);
    await cubit.initByOrderSwapLocalId(initial.localId);
    clearInteractions(getWallet);
    clearInteractions(getWalletTransaction);
    final updating = _copyOrderSwap(
      initial,
      localStatus: OrderSwapLocalStatus.payoutInProgress,
    );
    final completed = _copyOrderSwap(
      initial,
      localStatus: OrderSwapLocalStatus.completed,
    );

    updates.add(updating);
    updates.add(completed);
    await pumpEventQueue();

    expect(cubit.state.transaction?.orderSwap, completed);
    expect(cubit.state.walletTransaction, walletTransaction);
    expect(cubit.state.transaction?.labels?.single.label, 'coffee');
    verifyNever(() => getWallet.execute(any(), sync: any(named: 'sync')));
    verifyNever(
      () => getWalletTransaction.execute(
        txId: any(named: 'txId'),
        walletId: any(named: 'walletId'),
        sync: any(named: 'sync'),
      ),
    );
  });

  test(
    'order swap update clears a stale canonical wallet transaction',
    () async {
      final initial = _receiveOrderSwap();
      final walletTransaction = _walletTx(
        txId: initial.canonicalWalletTransactionId!,
        walletId: initial.canonicalWalletId!,
        network: LiquidNetwork.mainnet,
        direction: WalletTransactionDirection.incoming,
      );
      final updates = StreamController<OrderSwapRecord>.broadcast();
      addTearDown(updates.close);
      when(() => getTransactionOrderSwap.execute(initial.localId)).thenAnswer(
        (_) async => Ok<OrderSwapRecord, TransactionFailure>(initial),
      );
      when(
        () => getWalletTransaction.execute(
          txId: initial.canonicalWalletTransactionId!,
          walletId: initial.canonicalWalletId!,
          sync: false,
        ),
      ).thenAnswer(
        (_) async =>
            Ok<WalletTransaction?, TransactionFailure>(walletTransaction),
      );
      when(() => watchTransactionOrderSwap.execute(initial.localId)).thenAnswer(
        (_) => updates.stream.map(Ok<OrderSwapRecord, TransactionFailure>.new),
      );

      final cubit = buildCubit();
      addTearDown(cubit.close);
      await cubit.initByOrderSwapLocalId(initial.localId);
      final updated = _copyOrderSwap(
        initial,
        localStatus: OrderSwapLocalStatus.completed,
        order: _copyOrderSwapOrder(
          initial.order!,
          liquidTransactionId: 'replacement-txid',
        ),
      );

      updates.add(updated);
      await pumpEventQueue();

      expect(cubit.state.transaction?.orderSwap, updated);
      expect(cubit.state.walletTransaction, isNull);
      expect(cubit.state.transaction?.txId, 'replacement-txid');
    },
  );

  test('adds the wallet transaction after background sync completes', () async {
    final orderSwap = _receiveOrderSwap();
    final walletTransactions = StreamController<WalletTransaction>.broadcast();
    addTearDown(walletTransactions.close);
    when(() => getTransactionOrderSwap.execute(orderSwap.localId)).thenAnswer(
      (_) async => Ok<OrderSwapRecord, TransactionFailure>(orderSwap),
    );
    when(
      () => watchWalletTransactionByTxId.execute(
        txId: orderSwap.canonicalWalletTransactionId!,
        walletId: orderSwap.canonicalWalletId!,
      ),
    ).thenAnswer((_) => walletTransactions.stream);

    final cubit = buildCubit();
    addTearDown(cubit.close);
    await cubit.initByOrderSwapLocalId(orderSwap.localId);
    expect(cubit.state.walletTransaction, isNull);

    final walletTransaction = _walletTx(
      txId: orderSwap.canonicalWalletTransactionId!,
      walletId: orderSwap.canonicalWalletId!,
      network: LiquidNetwork.mainnet,
      direction: WalletTransactionDirection.incoming,
    );
    walletTransactions.add(walletTransaction);
    await pumpEventQueue();

    expect(cubit.state.walletTransaction, walletTransaction);
    expect(cubit.state.transaction?.orderSwap, orderSwap);
  });

  test('keeps a wallet sync result emitted during the initial load', () async {
    final orderSwap = _receiveOrderSwap();
    final walletTransactionLookup =
        Completer<Result<WalletTransaction?, TransactionFailure>>();
    final walletTransactions = StreamController<WalletTransaction>.broadcast();
    addTearDown(walletTransactions.close);
    when(() => getTransactionOrderSwap.execute(orderSwap.localId)).thenAnswer(
      (_) async => Ok<OrderSwapRecord, TransactionFailure>(orderSwap),
    );
    when(
      () => getWalletTransaction.execute(
        txId: orderSwap.canonicalWalletTransactionId!,
        walletId: orderSwap.canonicalWalletId!,
        sync: false,
      ),
    ).thenAnswer((_) => walletTransactionLookup.future);
    when(
      () => watchWalletTransactionByTxId.execute(
        txId: orderSwap.canonicalWalletTransactionId!,
        walletId: orderSwap.canonicalWalletId!,
      ),
    ).thenAnswer((_) => walletTransactions.stream);

    final cubit = buildCubit();
    addTearDown(cubit.close);
    final load = cubit.initByOrderSwapLocalId(orderSwap.localId);
    await pumpEventQueue();

    final walletTransaction = _walletTx(
      txId: orderSwap.canonicalWalletTransactionId!,
      walletId: orderSwap.canonicalWalletId!,
      network: LiquidNetwork.mainnet,
      direction: WalletTransactionDirection.incoming,
    );
    walletTransactions.add(walletTransaction);
    await pumpEventQueue();
    walletTransactionLookup.complete(
      Ok(
        _walletTx(
          txId: orderSwap.canonicalWalletTransactionId!,
          walletId: orderSwap.canonicalWalletId!,
          network: LiquidNetwork.mainnet,
          direction: WalletTransactionDirection.incoming,
          amountSat: 1,
        ),
      ),
    );
    await load;

    expect(cubit.state.walletTransaction, walletTransaction);
    expect(cubit.state.transaction?.orderSwap, orderSwap);
  });

  test('watches a replacement canonical wallet transaction', () async {
    final initial = _receiveOrderSwap();
    final orderUpdates = StreamController<OrderSwapRecord>.broadcast();
    final replacementTransactions =
        StreamController<WalletTransaction>.broadcast();
    addTearDown(orderUpdates.close);
    addTearDown(replacementTransactions.close);
    when(
      () => getTransactionOrderSwap.execute(initial.localId),
    ).thenAnswer((_) async => Ok<OrderSwapRecord, TransactionFailure>(initial));
    when(() => watchTransactionOrderSwap.execute(initial.localId)).thenAnswer(
      (_) =>
          orderUpdates.stream.map(Ok<OrderSwapRecord, TransactionFailure>.new),
    );
    when(
      () => watchWalletTransactionByTxId.execute(
        txId: 'replacement-txid',
        walletId: initial.canonicalWalletId!,
      ),
    ).thenAnswer((_) => replacementTransactions.stream);

    final cubit = buildCubit();
    addTearDown(cubit.close);
    await cubit.initByOrderSwapLocalId(initial.localId);
    final updated = _copyOrderSwap(
      initial,
      localStatus: OrderSwapLocalStatus.completed,
      order: _copyOrderSwapOrder(
        initial.order!,
        liquidTransactionId: 'replacement-txid',
      ),
    );
    orderUpdates.add(updated);
    await pumpEventQueue();

    final replacement = _walletTx(
      txId: 'replacement-txid',
      walletId: initial.canonicalWalletId!,
      network: LiquidNetwork.mainnet,
      direction: WalletTransactionDirection.incoming,
    );
    replacementTransactions.add(replacement);
    await pumpEventQueue();

    expect(cubit.state.walletTransaction, replacement);
    expect(cubit.state.transaction?.orderSwap, updated);
  });

  test('recovers a failed initial load from an order update', () async {
    final orderSwap = _receiveOrderSwap();
    final updates = StreamController<OrderSwapRecord>.broadcast();
    addTearDown(updates.close);
    var attempts = 0;
    when(() => getTransactionOrderSwap.execute(orderSwap.localId))
        .thenAnswer((_) async {
          if (attempts++ == 0) {
            return const Err<OrderSwapRecord, TransactionFailure>(
              TransactionNotFoundFailure(),
            );
          }
          return Ok(orderSwap);
        });
    when(() => watchTransactionOrderSwap.execute(orderSwap.localId)).thenAnswer(
      (_) => updates.stream.map(Ok<OrderSwapRecord, TransactionFailure>.new),
    );

    final cubit = buildCubit();
    addTearDown(cubit.close);
    await cubit.initByOrderSwapLocalId(orderSwap.localId);
    expect(cubit.state.transaction, isNull);

    updates.add(orderSwap);
    await pumpEventQueue();

    expect(cubit.state.transaction?.orderSwap, orderSwap);
    expect(cubit.state.failure, isNull);
    expect(cubit.state.failure, isNull);
  });

  test('retries the wallet transaction watcher after a stream error', () async {
    final orderSwap = _receiveOrderSwap();
    final orderUpdates = StreamController<OrderSwapRecord>.broadcast();
    final firstWatcher = StreamController<WalletTransaction>.broadcast();
    addTearDown(orderUpdates.close);
    addTearDown(firstWatcher.close);
    when(() => getTransactionOrderSwap.execute(orderSwap.localId)).thenAnswer(
      (_) async => Ok<OrderSwapRecord, TransactionFailure>(orderSwap),
    );
    when(() => watchTransactionOrderSwap.execute(orderSwap.localId)).thenAnswer(
      (_) =>
          orderUpdates.stream.map(Ok<OrderSwapRecord, TransactionFailure>.new),
    );
    var watcherCalls = 0;
    when(
      () => watchWalletTransactionByTxId.execute(
        txId: orderSwap.canonicalWalletTransactionId!,
        walletId: orderSwap.canonicalWalletId!,
      ),
    ).thenAnswer((_) {
      watcherCalls++;
      return watcherCalls == 1 ? firstWatcher.stream : const Stream.empty();
    });

    final cubit = buildCubit();
    addTearDown(cubit.close);
    await cubit.initByOrderSwapLocalId(orderSwap.localId);
    firstWatcher.addError(StateError('watch failed'));
    await pumpEventQueue();

    orderUpdates.add(orderSwap);
    await pumpEventQueue();

    expect(watcherCalls, 2);
  });

  test('carries a failed wallet load as a typed failure', () async {
    final orderSwap = _receiveOrderSwap();
    when(() => getTransactionOrderSwap.execute(orderSwap.localId)).thenAnswer(
      (_) async => Ok<OrderSwapRecord, TransactionFailure>(orderSwap),
    );
    when(() => getWallet.execute(orderSwap.canonicalWalletId!, sync: false))
        .thenAnswer(
          (_) async => const Err<WalletRegistration?, TransactionFailure>(
            TransactionUnexpectedFailure('wallet unavailable'),
          ),
        );

    final cubit = buildCubit();
    addTearDown(cubit.close);
    await cubit.initByOrderSwapLocalId(orderSwap.localId);

    // The raw reason stays in the log message; the UI only ever sees the
    // generic translation of this variant.
    expect(cubit.state.failure, isA<TransactionUnexpectedFailure>());
  });

  group('TransactionDetailsCubit.broadcastPayjoinOriginalTx guard', () {
    test(
      'does NOT broadcast once the session already completed via a real '
      'payjoin: re-broadcasting the lower-fee original would race an '
      'already-broadcast payjoin transaction spending the same inputs',
      () async {
        final payjoin = _sender(
          status: PayjoinStatus.completed,
          txId: 'real-payjoin-txid',
          proposalPsbt: 'cHNidP9wcm9wb3NhbA==',
        );
        when(() => getPayjoinById.execute(payjoin.uri)).thenAnswer(
          (_) async => Ok<PayjoinSession, TransactionFailure>(payjoin),
        );

        final cubit = buildCubit();
        addTearDown(cubit.close);
        await cubit.initByPayjoinId(payjoin.uri);

        expect(
          (await cubit.canBroadcastPayjoinOriginalTx() as Ok).value,
          isFalse,
        );

        expect(cubit.broadcastPayjoinOriginalTx(), isFalse);

        verifyNever(() => broadcastOriginalTransaction.execute(any()));
        expect(cubit.state.isBroadcastingPayjoinOriginalTx, isFalse);
      },
    );

    test('does not broadcast once marked aborted', () async {
      final payjoin = _sender(status: PayjoinStatus.aborted);
      when(() => getPayjoinById.execute(payjoin.uri)).thenAnswer(
        (_) async => Ok<PayjoinSession, TransactionFailure>(payjoin),
      );

      final cubit = buildCubit();
      addTearDown(cubit.close);
      await cubit.initByPayjoinId(payjoin.uri);

      expect(
        (await cubit.canBroadcastPayjoinOriginalTx() as Ok).value,
        isFalse,
      );

      expect(cubit.broadcastPayjoinOriginalTx(), isFalse);

      verifyNever(() => broadcastOriginalTransaction.execute(any()));
    });

    test('broadcasts while a proposal is not yet visible', () async {
      final payjoin = _sender(
        status: PayjoinStatus.proposed,
        proposalPsbt: 'cHNidP9wcm9wb3NhbA==',
      );
      when(() => getPayjoinById.execute(payjoin.uri)).thenAnswer(
        (_) async => Ok<PayjoinSession, TransactionFailure>(payjoin),
      );

      final cubit = buildCubit();
      addTearDown(cubit.close);
      await cubit.initByPayjoinId(payjoin.uri);

      expect((await cubit.canBroadcastPayjoinOriginalTx() as Ok).value, isTrue);

      final completed = _sender(status: PayjoinStatus.aborted);
      when(() => broadcastOriginalTransaction.execute(any())).thenAnswer(
        (_) async => Ok<PayjoinSession, TransactionFailure>(completed),
      );

      expect(cubit.broadcastPayjoinOriginalTx(), isTrue);
      await pumpEventQueue();

      verify(() => broadcastOriginalTransaction.execute(payjoin)).called(1);
      expect(cubit.state.payjoin, completed);
    });

    test('broadcasts while waiting for a proposal (the legitimate manual '
        'fallback)', () async {
      final payjoin = _sender(status: PayjoinStatus.requested);
      when(() => getPayjoinById.execute(payjoin.uri)).thenAnswer(
        (_) async => Ok<PayjoinSession, TransactionFailure>(payjoin),
      );
      final completed = _sender(status: PayjoinStatus.aborted);
      when(() => broadcastOriginalTransaction.execute(any())).thenAnswer(
        (_) async => Ok<PayjoinSession, TransactionFailure>(completed),
      );

      final cubit = buildCubit();
      addTearDown(cubit.close);
      await cubit.initByPayjoinId(payjoin.uri);

      expect((await cubit.canBroadcastPayjoinOriginalTx() as Ok).value, isTrue);

      expect(cubit.broadcastPayjoinOriginalTx(), isTrue);
      await pumpEventQueue();

      verify(() => broadcastOriginalTransaction.execute(payjoin)).called(1);
      expect(cubit.state.payjoin, completed);
    });

    test(
      'loads full wallet transaction details after fallback broadcast',
      () async {
        final payjoin = _sender(status: PayjoinStatus.requested);
        final completed = _sender(status: PayjoinStatus.aborted);
        final walletTx = _walletTx(txId: completed.originalTxId);
        var broadcasted = false;
        when(() => getPayjoinById.execute(payjoin.uri)).thenAnswer(
          (_) async => Ok<PayjoinSession, TransactionFailure>(
            broadcasted ? completed : payjoin,
          ),
        );
        when(() => broadcastOriginalTransaction.execute(payjoin))
            .thenAnswer((_) async {
              broadcasted = true;
              return Ok<PayjoinSession, TransactionFailure>(completed);
            });
        when(
          () => getWalletTransaction.execute(
            txId: completed.originalTxId,
            walletId: completed.walletId,
            sync: true,
          ),
        ).thenAnswer(
          (_) async => Ok<WalletTransaction?, TransactionFailure>(walletTx),
        );
        when(
          () => getTransactionsByTxId.execute(completed.originalTxId),
        ).thenAnswer(
          (_) async => Ok<List<Transaction>, TransactionFailure>(
            broadcasted
                ? [Transaction(walletTransaction: walletTx, payjoin: completed)]
                : [Transaction(payjoin: payjoin)],
          ),
        );

        final cubit = buildCubit();
        addTearDown(cubit.close);
        await cubit.initByPayjoinId(payjoin.uri);

        expect(cubit.broadcastPayjoinOriginalTx(), isTrue);
        await pumpEventQueue();

        expect(cubit.state.walletTransaction, walletTx);
        expect(cubit.state.payjoin, completed);
        expect(cubit.state.payjoin?.isAborted, isTrue);
      },
    );

    test('broadcasts the receiver fallback when it is available', () async {
      final payjoin = _receiver();
      when(() => getPayjoinById.execute(payjoin.id)).thenAnswer(
        (_) async => Ok<PayjoinSession, TransactionFailure>(payjoin),
      );
      final completed = _receiver(status: PayjoinStatus.aborted);
      when(() => broadcastOriginalTransaction.execute(any())).thenAnswer(
        (_) async => Ok<PayjoinSession, TransactionFailure>(completed),
      );

      final cubit = buildCubit();
      addTearDown(cubit.close);
      await cubit.initByPayjoinId(payjoin.id);

      expect((await cubit.canBroadcastPayjoinOriginalTx() as Ok).value, isTrue);
      expect(cubit.broadcastPayjoinOriginalTx(), isTrue);
      await pumpEventQueue();

      verify(() => broadcastOriginalTransaction.execute(payjoin)).called(1);
      expect(cubit.state.payjoin, completed);
    });

    test('a later successful load clears a failed broadcast', () async {
      // The broadcast button renders this failure inline, so without a clear
      // on the success path the error stays under a session that has since
      // moved on.
      final payjoin = _receiver();
      when(() => getPayjoinById.execute(payjoin.id)).thenAnswer(
        (_) async => Ok<PayjoinSession, TransactionFailure>(payjoin),
      );
      when(() => broadcastOriginalTransaction.execute(any())).thenAnswer(
        (_) async => const Err<PayjoinSession, TransactionFailure>(
          TransactionPayjoinBroadcastFailure('node rejected'),
        ),
      );

      final cubit = buildCubit();
      addTearDown(cubit.close);
      await cubit.initByPayjoinId(payjoin.id);

      expect(cubit.broadcastPayjoinOriginalTx(), isTrue);
      await pumpEventQueue();
      expect(cubit.state.payjoinBroadcastFailure, isNotNull);

      // A watcher-driven reload of the same session.
      await cubit.initByPayjoinId(payjoin.id);

      expect(cubit.state.payjoinBroadcastFailure, isNull);
    });

    test(
      'refresh retries an initial read failure and arms the watcher',
      () async {
        final payjoin = _sender(status: PayjoinStatus.requested);
        var reads = 0;
        when(() => getPayjoinById.execute(payjoin.id)).thenAnswer((_) async {
          if (reads++ == 0) {
            return const Err<PayjoinSession, TransactionFailure>(
              TransactionUnexpectedFailure('initial read failed'),
            );
          }
          return Ok<PayjoinSession, TransactionFailure>(payjoin);
        });

        final cubit = buildCubit();
        addTearDown(cubit.close);
        await cubit.initByPayjoinId(payjoin.id);
        expect(cubit.state.failure, isA<TransactionUnexpectedFailure>());

        await cubit.refresh();

        expect(cubit.state.failure, isNull);
        expect(cubit.state.payjoin, payjoin);
        verify(
          () => watchPayjoin.execute(
            ids: [payjoin.id],
            network: BitcoinNetwork.testnet,
          ),
        ).called(1);
      },
    );

    test('entry renders the session read after the watcher is armed', () async {
      final initial = _sender(status: PayjoinStatus.requested);
      final current = _sender(status: PayjoinStatus.aborted);
      var reads = 0;
      when(() => getPayjoinById.execute(initial.id)).thenAnswer(
        (_) async => Ok<PayjoinSession, TransactionFailure>(
          reads++ == 0 ? initial : current,
        ),
      );
      when(() => getTransactionsByTxId.execute(any())).thenAnswer(
        (_) async => Ok<List<Transaction>, TransactionFailure>([
          Transaction(payjoin: current),
        ]),
      );

      final cubit = buildCubit();
      addTearDown(cubit.close);
      await cubit.initByPayjoinId(initial.id);

      expect(cubit.state.payjoin, current);
      verify(() => getPayjoinById.execute(initial.id)).called(2);
      verify(
        () => watchPayjoin.execute(
          ids: [initial.id],
          network: BitcoinNetwork.testnet,
        ),
      ).called(1);
    });

    test(
      'reloads without an error when fallback becomes unavailable',
      () async {
        final payjoin = _sender(status: PayjoinStatus.requested);
        final completed = _sender(
          status: PayjoinStatus.completed,
          txId: 'payjoin-txid',
        );
        var fetches = 0;
        // Entry reads once to select the watch network and again to render.
        // The post-broadcast reload observes the completed session.
        when(() => getPayjoinById.execute(payjoin.id)).thenAnswer(
          (_) async => Ok<PayjoinSession, TransactionFailure>(
            fetches++ < 2 ? payjoin : completed,
          ),
        );
        when(() => broadcastOriginalTransaction.execute(payjoin)).thenAnswer(
          (_) async => const Err<PayjoinSession, TransactionFailure>(
            TransactionPayjoinFallbackUnavailableFailure(),
          ),
        );
        when(
          () => getWalletTransaction.execute(
            txId: completed.txId!,
            walletId: completed.walletId,
            sync: true,
          ),
        ).thenAnswer(
          (_) async => const Ok<WalletTransaction?, TransactionFailure>(null),
        );
        when(() => getTransactionsByTxId.execute(any())).thenAnswer(
          (_) async => Ok<List<Transaction>, TransactionFailure>([
            Transaction(payjoin: completed),
          ]),
        );

        final cubit = buildCubit();
        addTearDown(cubit.close);
        await cubit.initByPayjoinId(payjoin.id);

        expect(cubit.broadcastPayjoinOriginalTx(), isTrue);
        await pumpEventQueue();

        expect(cubit.state.payjoin, completed);
        expect(cubit.state.failure, isNull);
        expect(cubit.state.isBroadcastingPayjoinOriginalTx, isFalse);
      },
    );

    test('allows a manual retry once the repository\'s own internal '
        'fallback also gave up (expired, proposalPsbt still set)', () async {
      final payjoin = _sender(
        status: PayjoinStatus.expired,
        proposalPsbt: 'cHNidP9wcm9wb3NhbA==',
      );
      when(() => getPayjoinById.execute(payjoin.uri)).thenAnswer(
        (_) async => Ok<PayjoinSession, TransactionFailure>(payjoin),
      );
      final completed = _sender(status: PayjoinStatus.aborted);
      when(() => broadcastOriginalTransaction.execute(any())).thenAnswer(
        (_) async => Ok<PayjoinSession, TransactionFailure>(completed),
      );

      final cubit = buildCubit();
      addTearDown(cubit.close);
      await cubit.initByPayjoinId(payjoin.uri);

      expect(cubit.broadcastPayjoinOriginalTx(), isTrue);
      await pumpEventQueue();

      verify(() => broadcastOriginalTransaction.execute(payjoin)).called(1);
    });
  });

  group('TransactionDetailsCubit.retryPayjoinProposal', () {
    PayjoinSenderSession paused() => _sender(
      status: PayjoinStatus.proposed,
      proposalPsbt: 'cHNidP9wcm9wb3NhbA==',
      spendFailure: const PayjoinSpendBlockedFailure(),
      createdAt: DateTime.now().subtract(const Duration(minutes: 1)),
      expiresAt: DateTime.now().add(const Duration(minutes: 10)),
    );

    test(
      'retries the same retained proposal and adopts the resumed session',
      () async {
        final session = paused();
        when(() => getPayjoinById.execute(session.uri)).thenAnswer(
          (_) async => Ok<PayjoinSession, TransactionFailure>(session),
        );
        final resumed = _sender(status: PayjoinStatus.proposed);
        when(() => retryPayjoinProposal.execute(session)).thenAnswer(
          (_) async => Ok<PayjoinSession, TransactionFailure>(resumed),
        );

        final cubit = buildCubit();
        addTearDown(cubit.close);
        await cubit.initByPayjoinId(session.uri);

        expect(cubit.state.payjoin, session);
        expect(cubit.state.isRetryingPayjoinProposal, isFalse);

        expect(cubit.retryPayjoinProposal(), isTrue);
        expect(cubit.state.isRetryingPayjoinProposal, isTrue);

        await pumpEventQueue();

        verify(() => retryPayjoinProposal.execute(session)).called(1);
        expect(cubit.state.payjoin, resumed);
        expect(cubit.state.isRetryingPayjoinProposal, isFalse);
      },
    );

    test('renders a failed retry beside the action and re-arms it', () async {
      final session = paused();
      when(() => getPayjoinById.execute(session.uri)).thenAnswer(
        (_) async => Ok<PayjoinSession, TransactionFailure>(session),
      );
      when(() => retryPayjoinProposal.execute(session)).thenAnswer(
        (_) async => const Err(TransactionPayjoinProposalRetryFailure()),
      );

      final cubit = buildCubit();
      addTearDown(cubit.close);
      await cubit.initByPayjoinId(session.uri);

      expect(cubit.retryPayjoinProposal(), isTrue);
      await pumpEventQueue();

      expect(
        cubit.state.payjoinProposalRetryFailure,
        isA<TransactionPayjoinProposalRetryFailure>(),
      );
      expect(cubit.state.isRetryingPayjoinProposal, isFalse);
      expect(cubit.state.payjoin, session);
    });

    test('refuses a session that cannot retry its proposal', () async {
      final session = _sender(status: PayjoinStatus.proposed);
      when(() => getPayjoinById.execute(session.uri)).thenAnswer(
        (_) async => Ok<PayjoinSession, TransactionFailure>(session),
      );

      final cubit = buildCubit();
      addTearDown(cubit.close);
      await cubit.initByPayjoinId(session.uri);

      expect(cubit.retryPayjoinProposal(), isFalse);
      verifyNever(() => retryPayjoinProposal.execute(any()));
    });
  });

  group('TransactionDetailsCubit.retrySwap guard', () {
    test('does nothing and never calls the usecase when there is no swap in '
        'state', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);

      expect(cubit.state.swap, isNull);
      expect(cubit.retrySwap(), isFalse);

      verifyZeroInteractions(retrySwap);
      expect(cubit.state.retryingSwap, isFalse);
    });
  });

  group('TransactionDetailsCubit.initBySwapId handoff', () {
    final lockedUp = (Swap.chain(
      id: 'swap-1',
      keyIndex: 0,
      type: SwapType.bitcoinToLiquid,
      status: SwapStatus.paid,
      network: BitcoinNetwork.mainnet,
      creationTime: DateTime.utc(2026),
      sendWalletId: 'w1',
      receiveWalletId: 'w2',
      paymentAddress: 'address',
      paymentAmount: 1000,
      sendTxid: 'lockup-txid',
    ) as ChainSwap);

    test('keeps following the swap after it resolves to its wallet '
        'transaction', () async {
      var swap = lockedUp;
      final getSwap = _MockGetTransactionSwapUsecase();
      final watchSwap = _MockWatchTransactionSwapUsecase();
      final updates =
          StreamController<Result<Swap, TransactionFailure>>.broadcast();
      addTearDown(updates.close);
      when(() => getSwap.execute('swap-1')).thenAnswer((_) async => Ok(swap));
      when(() => watchSwap.execute('swap-1')).thenAnswer((_) => updates.stream);
      when(() => getTransactionsByTxId.execute('lockup-txid')).thenAnswer(
        (_) async => Ok<List<Transaction>, TransactionFailure>([
          Transaction(
            walletTransaction: _walletTx(txId: 'lockup-txid'),
            swap: swap,
          ),
        ]),
      );
      final cubit = buildCubit(
        getTransactionSwapUsecase: getSwap,
        watchTransactionSwapUsecase: watchSwap,
      );
      addTearDown(cubit.close);

      await cubit.initBySwapId('swap-1', walletId: 'w1');
      expect(cubit.state.transaction?.walletTransaction?.txId, 'lockup-txid');
      expect(cubit.state.swap, lockedUp);

      // The claim shows up on the swap long after the handoff.
      swap = lockedUp.copyWith(
        status: SwapStatus.completed,
        receiveTxid: 'claim-txid',
      );
      updates.add(Ok(swap));
      await pumpEventQueue();

      expect((cubit.state.swap as ChainSwap).receiveTxid, 'claim-txid');
      expect(
        settlementTargetOf(cubit.state.transaction),
        const TransactionSettlementTarget(
          walletId: 'w2',
          txId: 'claim-txid',
          isLiquid: true,
        ),
      );
      expect(updates.hasListener, isTrue);

      await cubit.close();
      expect(updates.hasListener, isFalse);
    });

    test('a wallet-txid entry watches the swap it resolves to', () async {
      var swap = lockedUp;
      final watchSwap = _MockWatchTransactionSwapUsecase();
      final updates =
          StreamController<Result<Swap, TransactionFailure>>.broadcast();
      addTearDown(updates.close);
      when(() => watchSwap.execute('swap-1')).thenAnswer((_) => updates.stream);
      when(() => getTransactionsByTxId.execute('lockup-txid')).thenAnswer(
        (_) async => Ok<List<Transaction>, TransactionFailure>([
          Transaction(
            walletTransaction: _walletTx(txId: 'lockup-txid'),
            swap: swap,
          ),
        ]),
      );
      final cubit = buildCubit(watchTransactionSwapUsecase: watchSwap);
      addTearDown(cubit.close);

      await cubit.initByWalletTxId('lockup-txid', walletId: 'w1');
      expect(cubit.state.swap, lockedUp);
      expect(updates.hasListener, isTrue);

      // A swap-only update (the claim) with no wallet event.
      swap = lockedUp.copyWith(
        status: SwapStatus.completed,
        receiveTxid: 'claim-txid',
      );
      updates.add(Ok(swap));
      await pumpEventQueue();

      expect((cubit.state.swap as ChainSwap).receiveTxid, 'claim-txid');
      expect(
        settlementTargetOf(cubit.state.transaction),
        const TransactionSettlementTarget(
          walletId: 'w2',
          txId: 'claim-txid',
          isLiquid: true,
        ),
      );

      await cubit.close();
      expect(updates.hasListener, isFalse);
    });

    test('closing during the handoff installs no listener', () async {
      final getSwap = _MockGetTransactionSwapUsecase();
      final watchSwap = _MockWatchTransactionSwapUsecase();
      final updates =
          StreamController<Result<Swap, TransactionFailure>>.broadcast();
      addTearDown(updates.close);
      final gate = Completer<Result<Swap, TransactionFailure>>();
      when(() => getSwap.execute('swap-1')).thenAnswer((_) => gate.future);
      when(() => watchSwap.execute('swap-1')).thenAnswer((_) => updates.stream);
      when(() => getTransactionsByTxId.execute('lockup-txid')).thenAnswer(
        (_) async => Ok<List<Transaction>, TransactionFailure>([
          Transaction(
            walletTransaction: _walletTx(txId: 'lockup-txid'),
            swap: lockedUp,
          ),
        ]),
      );
      final cubit = buildCubit(
        getTransactionSwapUsecase: getSwap,
        watchTransactionSwapUsecase: watchSwap,
      );

      final init = cubit.initBySwapId('swap-1', walletId: 'w1');
      await pumpEventQueue();
      await cubit.close();
      gate.complete(Ok(lockedUp));
      await init;
      await pumpEventQueue();

      expect(updates.hasListener, isFalse);
      verify(() => watchSwap.execute('swap-1')).called(1);
      verifyNever(
        () => watchWalletTransactionByTxId.execute(
          txId: any(named: 'txId'),
          walletId: any(named: 'walletId'),
        ),
      );
    });
  });

  group('TransactionDetailsCubit.retrySwap outcome', () {
    final claimable = Swap.lnReceive(
      id: 'swap-1',
      keyIndex: 0,
      type: SwapType.lightningToBitcoin,
      status: SwapStatus.claimable,
      network: BitcoinNetwork.mainnet,
      creationTime: DateTime.utc(2026),
      receiveWalletId: 'w1',
      invoice: 'lnbc1',
    );

    Future<TransactionDetailsCubit> cubitWithClaimableSwap() async {
      final getSwap = _MockGetTransactionSwapUsecase();
      final watchSwap = _MockWatchTransactionSwapUsecase();
      when(() => getSwap.execute('swap-1'))
          .thenAnswer((_) async => Ok(claimable));
      when(() => watchSwap.execute('swap-1'))
          .thenAnswer((_) => const Stream.empty());
      final cubit = buildCubit(
        getTransactionSwapUsecase: getSwap,
        watchTransactionSwapUsecase: watchSwap,
      );
      await cubit.initBySwapId('swap-1', walletId: 'w1');
      return cubit;
    }

    test('reflects the swap the engine returns after a retry', () async {
      final completed = claimable.copyWith(status: SwapStatus.completed);
      when(() => retrySwap.execute(swap: claimable))
          .thenAnswer((_) async => Ok(completed));
      final cubit = await cubitWithClaimableSwap();
      addTearDown(cubit.close);

      expect(cubit.retrySwap(), isTrue);
      await pumpEventQueue();

      expect(cubit.state.swap?.status, SwapStatus.completed);
      expect(cubit.state.swapRetryFailure, isNull);
      expect(cubit.state.retryingSwap, isFalse);
    });

    test('holds a retry failure when the engine refuses', () async {
      when(() => retrySwap.execute(swap: claimable)).thenAnswer(
        (_) async => const Err(SwapsNetworkFailure('electrum unreachable')),
      );
      final cubit = await cubitWithClaimableSwap();
      addTearDown(cubit.close);

      expect(cubit.retrySwap(), isTrue);
      await pumpEventQueue();

      expect(cubit.state.swapRetryFailure, isA<TransactionSwapRetryFailure>());
      expect(cubit.state.swap?.status, SwapStatus.claimable);
      expect(cubit.state.retryingSwap, isFalse);
    });
  });

  group('TransactionDetailsCubit.initByPayjoinId broadcast resolution', () {
    test('refresh retries a failed init by Payjoin transaction id', () async {
      final payjoin = _sender(status: PayjoinStatus.requested);
      var attempts = 0;
      when(() => getPayjoinByTxId.execute('payjoin-txid', walletId: 'w1'))
          .thenAnswer((_) async {
            if (attempts++ == 0) {
              return const Err<PayjoinSession, TransactionFailure>(
                TransactionUnexpectedFailure('storage unavailable'),
              );
            }
            return Ok(payjoin);
          });
      when(() => getPayjoinById.execute(payjoin.id)).thenAnswer(
        (_) async => Ok<PayjoinSession, TransactionFailure>(payjoin),
      );
      when(() => getTransactionsByTxId.execute(any())).thenAnswer(
        (_) async => Ok<List<Transaction>, TransactionFailure>([
          Transaction(payjoin: payjoin),
        ]),
      );

      final cubit = buildCubit();
      addTearDown(cubit.close);
      await cubit.initByPayjoinTxId('payjoin-txid', walletId: 'w1');

      expect(cubit.state.failure, isNotNull);

      await cubit.refresh();

      verify(() => getPayjoinByTxId.execute('payjoin-txid', walletId: 'w1'))
          .called(2);
      expect(cubit.state.failure, isNull);
      expect(cubit.state.payjoin, payjoin);
    });

    test(
      'resolves straight to the wallet transaction when the broadcast is '
      'already visible locally — the screen must show the pending bitcoin '
      'transaction, not payjoin-session-only data (observed live: a '
      'fallback-completed send showing a stale "requested" session)',
      () async {
        // Session row still lagging on requested, but the ORIGINAL
        // transaction (the fallback broadcast) is already in the wallet.
        final payjoin = _sender(status: PayjoinStatus.requested);
        when(() => getPayjoinById.execute(payjoin.uri)).thenAnswer(
          (_) async => Ok<PayjoinSession, TransactionFailure>(payjoin),
        );
        when(() => getTransactionsByTxId.execute('sender-orig-txid'))
            .thenAnswer(
              (_) async => Ok<List<Transaction>, TransactionFailure>([
                Transaction(
                  walletTransaction: _walletTx(txId: 'sender-orig-txid'),
                  payjoin: payjoin,
                ),
              ]),
            );

        final cubit = buildCubit();
        addTearDown(cubit.close);
        await cubit.initByPayjoinId(payjoin.uri);

        expect(cubit.state.transaction?.walletTransaction, isNotNull);
        expect(
          cubit.state.transaction?.walletTransaction?.txId,
          'sender-orig-txid',
        );
        // And the displayed payjoin status derives "aborted" (fallback)
        // from the original transaction being the one on-chain, despite
        // the stale session row.
        expect(
          cubit.state.transaction?.displayPayjoinStatus,
          PayjoinStatus.aborted,
        );
      },
    );

    test('prefers the payjoin transaction over the original when the session '
        'completed for real', () async {
      final payjoin = _sender(
        status: PayjoinStatus.completed,
        txId: 'real-payjoin-txid',
        proposalPsbt: 'cHNidP9wcm9wb3NhbA==',
      );
      when(() => getPayjoinById.execute(payjoin.uri)).thenAnswer(
        (_) async => Ok<PayjoinSession, TransactionFailure>(payjoin),
      );
      when(() => getTransactionsByTxId.execute('real-payjoin-txid')).thenAnswer(
        (_) async => Ok<List<Transaction>, TransactionFailure>([
          Transaction(
            walletTransaction: _walletTx(txId: 'real-payjoin-txid'),
            payjoin: payjoin,
          ),
        ]),
      );

      final cubit = buildCubit();
      addTearDown(cubit.close);
      await cubit.initByPayjoinId(payjoin.uri);

      expect(
        cubit.state.transaction?.walletTransaction?.txId,
        'real-payjoin-txid',
      );
      expect(
        cubit.state.transaction?.displayPayjoinStatus,
        PayjoinStatus.completed,
      );
    });

    test('receiver with a published proposal syncs the negotiated transaction '
        'and converges from in progress to completed', () async {
      final payjoin = _receiver(
        status: PayjoinStatus.proposed,
        txId: 'receiver-payjoin-txid',
        hasProposal: true,
      );
      final completed = _receiver(
        status: PayjoinStatus.completed,
        txId: 'receiver-payjoin-txid',
        hasProposal: true,
      );
      var visible = false;
      when(() => getPayjoinById.execute(payjoin.id)).thenAnswer(
        (_) async => Ok<PayjoinSession, TransactionFailure>(
          visible ? completed : payjoin,
        ),
      );
      when(() => getTransactionsByTxId.execute('receiver-payjoin-txid'))
          .thenAnswer(
            (_) async => Ok<List<Transaction>, TransactionFailure>([
              if (visible)
                Transaction(
                  walletTransaction: _walletTx(txId: 'receiver-payjoin-txid'),
                  payjoin: payjoin,
                )
              else
                Transaction(payjoin: payjoin),
            ]),
          );
      when(() => getTransactionsByTxId.execute('receiver-orig-txid'))
          .thenAnswer(
            (_) async => Ok<List<Transaction>, TransactionFailure>([
              Transaction(payjoin: payjoin),
            ]),
          );
      when(
        () => getWalletTransaction.execute(
          txId: 'receiver-payjoin-txid',
          walletId: 'w1',
          sync: true,
        ),
      ).thenAnswer((_) async {
        visible = true;
        return Ok<WalletTransaction?, TransactionFailure>(
          _walletTx(txId: 'receiver-payjoin-txid'),
        );
      });

      final cubit = buildCubit();
      addTearDown(cubit.close);
      await cubit.initByPayjoinId(payjoin.id);

      expect(cubit.state.walletTransaction?.txId, 'receiver-payjoin-txid');
      expect(
        cubit.state.transaction?.displayPayjoinStatus,
        PayjoinStatus.completed,
      );
      expect(cubit.state.payjoin, completed);
      expect(
        (await cubit.canBroadcastPayjoinOriginalTx() as Ok).value,
        isFalse,
      );
    });

    test('stays on payjoin-session data while nothing is broadcast, without '
        'firing a targeted sync for a still-ongoing session', () async {
      final payjoin = _sender(status: PayjoinStatus.requested);
      when(() => getPayjoinById.execute(payjoin.uri)).thenAnswer(
        (_) async => Ok<PayjoinSession, TransactionFailure>(payjoin),
      );
      // Nothing visible in any wallet for either txid.
      when(() => getTransactionsByTxId.execute(any())).thenAnswer(
        (_) async => Ok<List<Transaction>, TransactionFailure>([
          Transaction(payjoin: payjoin),
        ]),
      );

      final cubit = buildCubit();
      addTearDown(cubit.close);
      await cubit.initByPayjoinId(payjoin.uri);

      expect(cubit.state.transaction?.walletTransaction, isNull);
      expect(cubit.state.payjoin, payjoin);
      verifyNever(() => getWallet.execute(any(), sync: true));
    });

    test('waits for a forced sync\'d lookup and lands DIRECTLY on the wallet '
        'transaction when the broadcast was not visible locally yet — no '
        'payjoin-session placeholder that swaps out moments later '
        '(observed live on the receiver side of an aborted payjoin)', () async {
      final payjoin = _sender(status: PayjoinStatus.aborted);
      when(() => getPayjoinById.execute(payjoin.uri)).thenAnswer(
        (_) async => Ok<PayjoinSession, TransactionFailure>(payjoin),
      );

      // Invisible locally until the forced sync'd lookup pulls it in.
      var visible = false;
      when(() => getTransactionsByTxId.execute('sender-orig-txid')).thenAnswer(
        (_) async => Ok<List<Transaction>, TransactionFailure>([
          if (visible)
            Transaction(
              walletTransaction: _walletTx(txId: 'sender-orig-txid'),
              payjoin: payjoin,
            )
          else
            Transaction(payjoin: payjoin),
        ]),
      );
      when(
        () => getWalletTransaction.execute(
          txId: 'sender-orig-txid',
          walletId: 'w1',
          sync: true,
        ),
      ).thenAnswer((_) async {
        visible = true;
        return Ok<WalletTransaction?, TransactionFailure>(
          _walletTx(txId: 'sender-orig-txid'),
        );
      });

      final cubit = buildCubit();
      addTearDown(cubit.close);
      await cubit.initByPayjoinId(payjoin.uri);

      expect(
        cubit.state.transaction?.walletTransaction?.txId,
        'sender-orig-txid',
      );
      expect(
        cubit.state.transaction?.displayPayjoinStatus,
        PayjoinStatus.aborted,
      );
    });

    test(
      'does not force a sync\'d lookup for a still-ongoing session',
      () async {
        final payjoin = _sender(status: PayjoinStatus.requested);
        when(() => getPayjoinById.execute(payjoin.uri)).thenAnswer(
          (_) async => Ok<PayjoinSession, TransactionFailure>(payjoin),
        );
        when(() => getTransactionsByTxId.execute(any())).thenAnswer(
          (_) async => Ok<List<Transaction>, TransactionFailure>([
            Transaction(payjoin: payjoin),
          ]),
        );

        final cubit = buildCubit();
        addTearDown(cubit.close);
        await cubit.initByPayjoinId(payjoin.uri);

        verifyNever(
          () => getWalletTransaction.execute(
            txId: any(named: 'txId'),
            walletId: any(named: 'walletId'),
            sync: any(named: 'sync'),
          ),
        );
      },
    );

    test('fires a targeted wallet sync when the session is resolved but its '
        'broadcast transaction is not visible locally yet', () async {
      final payjoin = _sender(status: PayjoinStatus.aborted);
      when(() => getPayjoinById.execute(payjoin.uri)).thenAnswer(
        (_) async => Ok<PayjoinSession, TransactionFailure>(payjoin),
      );
      when(() => getTransactionsByTxId.execute(any())).thenAnswer(
        (_) async => Ok<List<Transaction>, TransactionFailure>([
          Transaction(payjoin: payjoin),
        ]),
      );

      final cubit = buildCubit();
      addTearDown(cubit.close);
      await cubit.initByPayjoinId(payjoin.uri);
      await pumpEventQueue();

      expect(cubit.state.transaction?.walletTransaction, isNull);
      verify(() => getWallet.execute('w1', sync: true)).called(1);
    });
  });

  group('TransactionDetailsCubit receive minimum', () {
    test(
      'reads the receive minimum for a receiver payjoin and emits it',
      () async {
        final payjoin = _receiver(status: PayjoinStatus.requested);
        when(() => getPayjoinById.execute(payjoin.id)).thenAnswer(
          (_) async => Ok<PayjoinSession, TransactionFailure>(payjoin),
        );
        when(() => getPayjoinReceiveMinimum.execute())
            .thenAnswer((_) async => 25000);

        final cubit = buildCubit();
        addTearDown(cubit.close);
        await cubit.initByPayjoinId(payjoin.id);
        await pumpEventQueue();

        expect(cubit.state.payjoinReceiveMinimumSat, 25000);
        verify(() => getPayjoinReceiveMinimum.execute()).called(1);
      },
    );

    test('stays generic when the minimum cannot be read', () async {
      final payjoin = _receiver(status: PayjoinStatus.requested);
      when(() => getPayjoinById.execute(payjoin.id)).thenAnswer(
        (_) async => Ok<PayjoinSession, TransactionFailure>(payjoin),
      );
      when(() => getPayjoinReceiveMinimum.execute())
          .thenAnswer((_) async => null);

      final cubit = buildCubit();
      addTearDown(cubit.close);
      await cubit.initByPayjoinId(payjoin.id);
      await pumpEventQueue();

      expect(cubit.state.payjoinReceiveMinimumSat, isNull);
      expect(cubit.state.transaction?.payjoin, payjoin);
    });

    test('never reads it for a sender payjoin', () async {
      final payjoin = _sender(status: PayjoinStatus.requested);
      when(() => getPayjoinById.execute(payjoin.uri)).thenAnswer(
        (_) async => Ok<PayjoinSession, TransactionFailure>(payjoin),
      );

      final cubit = buildCubit();
      addTearDown(cubit.close);
      await cubit.initByPayjoinId(payjoin.uri);
      await pumpEventQueue();

      verifyNever(() => getPayjoinReceiveMinimum.execute());
      expect(cubit.state.payjoinReceiveMinimumSat, isNull);
    });

    test(
      'reads it once while the screen converges to the wallet transaction',
      () async {
        final payjoin = _receiver(status: PayjoinStatus.requested);
        when(() => getPayjoinById.execute(payjoin.id)).thenAnswer(
          (_) async => Ok<PayjoinSession, TransactionFailure>(payjoin),
        );
        when(() => getPayjoinReceiveMinimum.execute())
            .thenAnswer((_) async => 10000);

        final cubit = buildCubit();
        addTearDown(cubit.close);
        await cubit.initByPayjoinId(payjoin.id);
        await pumpEventQueue();

        when(() => getTransactionsByTxId.execute('tx')).thenAnswer(
          (_) async => Ok<List<Transaction>, TransactionFailure>([
            Transaction(
              walletTransaction: _walletTx(txId: 'tx'),
              payjoin: payjoin,
            ),
          ]),
        );
        await cubit.initByWalletTxId('tx', walletId: 'w1');
        await pumpEventQueue();

        expect(cubit.state.payjoinReceiveMinimumSat, 10000);
        verify(() => getPayjoinReceiveMinimum.execute()).called(1);
      },
    );
  });

  group('TransactionDetailsCubit payjoin reactivity on the by-tx-id path', () {
    test(
      'a payjoin event reloads the details immediately — the manual-broadcast '
      'guard flips the moment the repository resolves the session, without '
      'waiting for a wallet sync (observed live: a stale "Send without '
      'payjoin" button lingering after the fallback had already broadcast)',
      () async {
        final ongoing = _sender(status: PayjoinStatus.requested);
        final completedViaFallback = _sender(status: PayjoinStatus.aborted);
        final payjoinEvents = StreamController<PayjoinSession>.broadcast();
        addTearDown(payjoinEvents.close);

        var loadCount = 0;
        when(() => getTransactionsByTxId.execute(any())).thenAnswer(
          (_) async => Ok<List<Transaction>, TransactionFailure>([
            Transaction(
              payjoin: loadCount++ == 0 ? ongoing : completedViaFallback,
            ),
          ]),
        );
        when(
          () => watchPayjoin.execute(
            ids: [ongoing.id],
            network: BitcoinNetwork.testnet,
          ),
        ).thenAnswer(
          (_) => payjoinEvents.stream.map(
            Ok<PayjoinSession, TransactionFailure>.new,
          ),
        );

        final cubit = buildCubit();
        addTearDown(cubit.close);
        await cubit.initByWalletTxId('sender-orig-txid', walletId: 'w1');

        expect(cubit.state.payjoin?.canManuallyBroadcastOriginal, isTrue);
        when(
          () => broadcastOriginalTransaction.canExecute(completedViaFallback),
        ).thenAnswer((_) async => const Ok(false));

        payjoinEvents.add(completedViaFallback);
        await pumpEventQueue();

        // The aborted event hides the action immediately, without waiting for
        // the fallback transaction to appear in the wallet transaction list.
        expect(cubit.state.payjoin?.isAborted, isTrue);
        expect(cubit.state.payjoin?.isOngoing, isFalse);
        expect(
          (await cubit.canBroadcastPayjoinOriginalTx() as Ok).value,
          isFalse,
        );
      },
    );

    test('a TERMINAL payjoin event with no wallet transaction on screen yet '
        'fires a targeted sync of the wallet, so the broadcast transaction '
        'shows up promptly instead of at the next scheduled sync', () async {
      final ongoing = _sender(status: PayjoinStatus.requested);
      final completedViaFallback = _sender(status: PayjoinStatus.aborted);
      final payjoinEvents = StreamController<PayjoinSession>.broadcast();
      addTearDown(payjoinEvents.close);

      var loadCount = 0;
      when(() => getTransactionsByTxId.execute(any())).thenAnswer(
        (_) async => Ok<List<Transaction>, TransactionFailure>([
          Transaction(
            payjoin: loadCount++ == 0 ? ongoing : completedViaFallback,
          ),
        ]),
      );
      when(
        () => watchPayjoin.execute(
          ids: [ongoing.id],
          network: BitcoinNetwork.testnet,
        ),
      ).thenAnswer(
        (_) => payjoinEvents.stream.map(
          Ok<PayjoinSession, TransactionFailure>.new,
        ),
      );

      final cubit = buildCubit();
      addTearDown(cubit.close);
      await cubit.initByWalletTxId('sender-orig-txid', walletId: 'w1');

      payjoinEvents.add(completedViaFallback);
      await pumpEventQueue();

      verify(() => getWallet.execute('w1', sync: true)).called(1);
    });

    test(
      'a NON-terminal payjoin event does not fire the targeted sync',
      () async {
        final ongoing = _sender(status: PayjoinStatus.requested);
        final proposed = _sender(
          status: PayjoinStatus.proposed,
          proposalPsbt: 'cHNidP9wcm9wb3NhbA==',
        );
        final payjoinEvents = StreamController<PayjoinSession>.broadcast();
        addTearDown(payjoinEvents.close);

        var loadCount = 0;
        when(() => getTransactionsByTxId.execute(any())).thenAnswer(
          (_) async => Ok<List<Transaction>, TransactionFailure>([
            Transaction(payjoin: loadCount++ == 0 ? ongoing : proposed),
          ]),
        );
        when(
          () => watchPayjoin.execute(
            ids: [ongoing.id],
            network: BitcoinNetwork.testnet,
          ),
        ).thenAnswer(
          (_) => payjoinEvents.stream.map(
            Ok<PayjoinSession, TransactionFailure>.new,
          ),
        );

        final cubit = buildCubit();
        addTearDown(cubit.close);
        await cubit.initByWalletTxId('sender-orig-txid', walletId: 'w1');

        payjoinEvents.add(proposed);
        await pumpEventQueue();

        expect(cubit.state.payjoin?.status, PayjoinStatus.proposed);
        verifyNever(() => getWallet.execute(any(), sync: true));
      },
    );
  });

  group('TransactionDetailsCubit.initByOrderId transaction resolution', () {
    // _loadDetailsByOrderId looks the txid up, then hands it to
    // initByWalletTxId, which looks it up again — so the usecase is called
    // more than once per init. What matters is which txid was asked for, not
    // how often, hence capture over a call count.
    void expectResolvedTxIds(String txId) {
      final resolved = verify(() => getTransactionsByTxId.execute(captureAny()))
          .captured;
      expect(resolved, isNotEmpty);
      expect(resolved, everyElement(txId));
    }

    test('resolves the payjoin txid when the order has no txid yet', () async {
      // The exchange can know the payjoin it broadcast before it reports its
      // own payout txid. Without the fallback the screen stays on order-only
      // details, with no payjoin shown and no watcher armed.
      final order = _buyOrder(payjoinTxId: 'payjoin-txid');
      when(() => getOrder.execute('order-1'))
          .thenAnswer((_) async => Ok<Order, TransactionFailure>(order));
      when(() => getTransactionsByTxId.execute(any())).thenAnswer(
        (_) async => Ok<List<Transaction>, TransactionFailure>([
          Transaction(payjoin: _receiver(), order: order),
        ]),
      );

      final cubit = buildCubit();
      addTearDown(cubit.close);
      await cubit.initByOrderId('order-1');

      expectResolvedTxIds('payjoin-txid');
    });

    test('prefers the order txid when both are known', () async {
      final order = _buyOrder(
        bitcoinTransactionId: 'payout-txid',
        payjoinTxId: 'payjoin-txid',
      );
      when(() => getOrder.execute('order-1'))
          .thenAnswer((_) async => Ok<Order, TransactionFailure>(order));
      when(() => getTransactionsByTxId.execute(any())).thenAnswer(
        (_) async => Ok<List<Transaction>, TransactionFailure>([
          Transaction(payjoin: _receiver(), order: order),
        ]),
      );

      final cubit = buildCubit();
      addTearDown(cubit.close);
      await cubit.initByOrderId('order-1');

      expectResolvedTxIds('payout-txid');
    });

    test(
      'shows an order with a txid before its wallet transaction exists',
      () async {
        final order = _buyOrder(bitcoinTransactionId: 'payout-txid');
        when(() => getOrder.execute('order-1'))
            .thenAnswer((_) async => Ok<Order, TransactionFailure>(order));
        when(() => getTransactionsByTxId.execute('payout-txid')).thenAnswer(
          (_) async => Ok<List<Transaction>, TransactionFailure>([
            Transaction(order: order),
          ]),
        );
        final cubit = buildCubit();
        addTearDown(cubit.close);

        await cubit.initByOrderId('order-1');

        expect(cubit.state.transaction?.order, order);
        expect(cubit.state.isLoading, isFalse);
        expect(cubit.state.hasLoadError, isFalse);
        verifyNever(
          () => watchWalletTransactionByTxId.execute(
            txId: any(named: 'txId'),
            walletId: any(named: 'walletId'),
          ),
        );
      },
    );

    test('falls back to order-only details when no txid is known', () async {
      final order = _buyOrder();
      when(() => getOrder.execute('order-1'))
          .thenAnswer((_) async => Ok<Order, TransactionFailure>(order));

      final cubit = buildCubit();
      addTearDown(cubit.close);
      await cubit.initByOrderId('order-1');

      verifyNever(() => getTransactionsByTxId.execute(any()));
      expect(cubit.state.transaction?.order, order);
    });
  });
}

Order _buyOrder({String? bitcoinTransactionId, String? payjoinTxId}) =>
    Order.buy(
      orderId: 'order-1',
      orderType: OrderType.buy,
      message: OrderMessage(code: '', message: ''),
      orderNumber: 1,
      payinAmount: 100,
      payinCurrency: 'CAD',
      payoutAmount: 0.001,
      payoutCurrency: 'BTC',
      payinMethod: OrderPaymentMethod.eTransfer,
      payoutMethod: OrderPaymentMethod.bitcoin,
      orderStatus: OrderStatus.inProgress,
      payinStatus: OrderPayinStatus.completed,
      payoutStatus: OrderPayoutStatus.completed,
      createdAt: DateTime.utc(2026, 8, 19),
      bitcoinTransactionId: bitcoinTransactionId,
      payjoinDetails: payjoinTxId == null
          ? null
          : OrderPayjoinDetails(txid: payjoinTxId),
      isTestnet: false,
    );

OrderSwapRecord _receiveOrderSwap() {
  final createdAt = DateTime.utc(2026, 8, 10);
  return OrderSwapRecord(
    localId: 'receive-local',
    purpose: OrderSwapPurpose.receiveLightning,
    network: LiquidNetwork.mainnet,
    inNetwork: OrderSwapNetwork.lightning,
    outNetwork: OrderSwapNetwork.liquid,
    isInAmountFixed: true,
    requestedAmountSat: BigInt.from(20000),
    destinationWalletId: 'liquid-wallet',
    destination: 'liquid-address',
    fallback: 'atomic-refund',
    order: OrderSwap(
      orderId: 'receive-order',
      orderNumber: 1,
      inNetwork: OrderSwapNetwork.lightning,
      outNetwork: OrderSwapNetwork.liquid,
      payinAmountSat: BigInt.from(20000),
      payoutAmountSat: BigInt.from(19800),
      payinCurrency: 'BTCLN',
      payoutCurrency: 'LBTC',
      payinMethod: 'Lightning',
      payoutMethod: 'Liquid',
      orderType: 'Swap',
      orderStatus: 'Completed',
      payinStatus: 'Completed',
      payoutStatus: 'Completed',
      messageCode: 'COMPLETED',
      liquidTransactionId: 'liquid-payout-txid',
      createdAt: createdAt,
      confirmationDeadline: createdAt.add(const Duration(minutes: 5)),
    ),
    createdAt: createdAt,
    localStatus: OrderSwapLocalStatus.completed,
  );
}

OrderSwapRecord _copyOrderSwap(
  OrderSwapRecord record, {
  required OrderSwapLocalStatus localStatus,
  OrderSwap? order,
}) => OrderSwapRecord(
  localId: record.localId,
  requestId: record.requestId,
  purpose: record.purpose,
  network: record.network,
  inNetwork: record.inNetwork,
  outNetwork: record.outNetwork,
  isInAmountFixed: record.isInAmountFixed,
  requestedAmountSat: record.requestedAmountSat,
  sourceWalletId: record.sourceWalletId,
  destinationWalletId: record.destinationWalletId,
  destination: record.destination,
  fallback: record.fallback,
  note: record.note,
  localPayinTransactionId: record.localPayinTransactionId,
  order: order ?? record.order,
  createdAt: record.createdAt,
  localStatus: localStatus,
);

OrderSwap _copyOrderSwapOrder(
  OrderSwap order, {
  required String liquidTransactionId,
}) => OrderSwap(
  orderId: order.orderId,
  orderNumber: order.orderNumber,
  inNetwork: order.inNetwork,
  outNetwork: order.outNetwork,
  payinAmountSat: order.payinAmountSat,
  payoutAmountSat: order.payoutAmountSat,
  payinCurrency: order.payinCurrency,
  payoutCurrency: order.payoutCurrency,
  payinMethod: order.payinMethod,
  payoutMethod: order.payoutMethod,
  orderType: order.orderType,
  orderStatus: order.orderStatus,
  payinStatus: order.payinStatus,
  payoutStatus: order.payoutStatus,
  messageCode: order.messageCode,
  bitcoinAddress: order.bitcoinAddress,
  liquidAddress: order.liquidAddress,
  lightningInvoice: order.lightningInvoice,
  bitcoinTransactionId: order.bitcoinTransactionId,
  liquidTransactionId: liquidTransactionId,
  createdAt: order.createdAt,
  confirmationDeadline: order.confirmationDeadline,
  completedAt: order.completedAt,
  sentAt: order.sentAt,
);

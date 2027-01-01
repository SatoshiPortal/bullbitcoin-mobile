import 'dart:io';

import 'package:bull_logger/bull_logger.dart';
import 'package:swaps/src/data/swap_integrations.dart';
import 'package:swaps/src/domain/entities/zero_conf_policy.dart';
import 'package:swaps/src/log.dart';
import 'package:primitives/primitives.dart'
    show
        BitcoinNetwork,
        LiquidNetwork,
        Network,
        NetworkEnv,
        NetworkPersistenceCode;
import 'package:rust_bindings/boltz.dart' as frb;
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart' show Err, Ok;
import 'package:swaps/src/data/boltz_api.dart';
import 'package:swaps/src/data/models/swap_master_key_model.dart';
import 'package:swaps/src/data/boltz_swap_repository.dart';
import 'package:swaps/src/domain/boltz_swaps.dart';
import 'package:swaps/src/domain/entities/derived_swap_master_key.dart';
import 'package:swaps/src/domain/entities/restored_swap.dart';
import 'package:swaps/src/domain/entities/pending_claim.dart';
import 'package:swaps/src/domain/entities/swap.dart';
import 'package:swaps/src/domain/entities/swap_failure.dart';
import 'package:swaps/src/data/models/swap_model.dart';
import 'package:swaps/src/data/models/swap_network.dart';
import 'package:swaps/src/data/swap_storage.dart';
import 'package:swaps/src/domain/entities/swap_tx_outspend.dart';
import 'package:swaps/src/data/models/swap_tx_outspend_model.dart';
import 'package:swaps/src/util.dart';
import 'package:drift/native.dart';
import 'package:swaps/src/data/db/boltz_swaps_database.dart';
import 'package:swaps/src/data/db/drift_swap_row_store.dart';
import 'package:test/test.dart';

import 'support/real_swap_backends.dart';

class _MockBoltzDatasource extends Mock implements BoltzDatasource {}

class _MockSwapStorage extends Mock implements SwapStorage {}

class _RecordingLogger extends Fake implements Logger {
  final messages = <String>[];
  final errors = <Object>[];
  final traces = <StackTrace>[];

  @override
  void fine(Object? message, {Object? error, StackTrace? trace}) {
    messages.add('$message');
    if (error != null) errors.add(error);
    if (trace != null) traces.add(trace);
  }

  @override
  void info(Object? message, {Object? error, StackTrace? trace}) {
    messages.add('$message');
    if (error != null) errors.add(error);
    if (trace != null) traces.add(trace);
  }

  @override
  void warning(Object? message, {Object? error, StackTrace? trace}) {
    messages.add('$message');
    if (error != null) errors.add(error);
    if (trace != null) traces.add(trace);
  }

  @override
  void severe({
    required Object error,
    StackTrace? trace,
    String? message,
    Object? category,
  }) {
    if (message != null) messages.add(message);
    errors.add(error);
    if (trace != null) traces.add(trace);
  }

  @override
  Future<void> flush() async {}
}

class _CapturedReport {
  final String? message;
  final Object exception;
  final StackTrace stackTrace;
  final ReportCategory category;

  const _CapturedReport({
    required this.message,
    required this.exception,
    required this.stackTrace,
    required this.category,
  });
}

class _RecordingReporter implements LoggerReporter {
  final errorReports = <_CapturedReport>[];

  @override
  void reportError({
    String? message,
    required Object exception,
    required StackTrace stackTrace,
    required ReportCategory category,
  }) {
    errorReports.add(
      _CapturedReport(
        message: message,
        exception: exception,
        stackTrace: stackTrace,
        category: category,
      ),
    );
  }

  @override
  Future<void> reportShout({
    required String message,
    Object? exception,
    StackTrace? stackTrace,
    ReportCategory? category,
  }) async {}
}

class _PassthroughElectrum implements ElectrumRunner {
  final bool custom;
  final int servers;

  _PassthroughElectrum({this.custom = false, this.servers = 1});

  static const connection = ElectrumConnection(
    url: 'ssl://working.electrum:50002',
    validateDomain: true,
    timeout: 10,
  );

  @override
  Future<T> run<T>({
    required bool isLiquid,
    required NetworkEnv environment,
    required Future<T> Function(ElectrumConnection connection) operation,
    bool Function(Object error)? isTransient,
  }) async {
    for (var server = 1; ; server++) {
      try {
        return await operation(connection);
      } catch (e) {
        if (server >= servers || !(isTransient?.call(e) ?? false)) rethrow;
      }
    }
  }

  @override
  Future<bool> usesCustomServers({
    required bool isLiquid,
    required NetworkEnv environment,
  }) async => custom;
}

class _FakeLockupChain implements LockupChain {
  String? txid = 'computed-txid';
  bool known = false;
  bool lookupFails = false;

  @override
  Future<String?> txidOf({
    required String signedTx,
    required bool isLiquid,
  }) async => txid;

  LockupBroadcast outcome = const LockupOutcomeUnknown();
  final broadcasts = <String>[];

  @override
  Future<bool> isKnown({
    required String txid,
    required String signedTx,
    required bool isLiquid,
    required NetworkEnv environment,
  }) async => lookupFails ? throw StateError('lookup failed') : known;

  @override
  Future<LockupBroadcast> broadcast({
    required String signedTx,
    required bool isLiquid,
    required NetworkEnv environment,
    void Function()? requireAdmission,
  }) async {
    requireAdmission?.call();
    broadcasts.add(signedTx);
    return outcome;
  }
}

void main() {
  late _MockBoltzDatasource boltz;
  late _FakeLockupChain lockupChain;
  final stores = <SwapModel>[];
  late _MockSwapStorage storage;
  final walletTxs = <String, SwapWalletTx>{};
  var refreshedHistoryUnavailable = false;

  SwapModel chainModel({
    String status = 'refundable',
    String? receiveTxid,
    String? refundTxid,
    String? sendTxid = 'lockup-txid',
    String? refundAddress = 'lq1refund',
    int? claimFees,
    String? pendingLockupTx,
    String? pendingLockupTxid,
    PendingClaim? pendingClaim,
    int refusedClaims = 0,
    SwapType type = SwapType.liquidToBitcoin,
  }) => SwapModel.chain(
    id: 'D5gdAL9UI29W',
    type: type.name,
    status: status,
    network: swapNetworkForType(type, NetworkEnv.mainnet).persistenceCode,
    keyIndex: 0,
    creationTime: DateTime(2026, 7).millisecondsSinceEpoch,
    sendWalletId: 'w-liquid',
    receiveWalletId: 'w-btc',
    paymentAddress: 'lq1lockup',
    paymentAmount: 100000,
    sendTxid: sendTxid,
    receiveTxid: receiveTxid,
    refundTxid: refundTxid,
    refundAddress: refundAddress,
    claimFees: claimFees,
    pendingLockupTx: pendingLockupTx,
    pendingLockupTxid: pendingLockupTxid,
    preimageSent: pendingClaim != null,
    pendingClaimTx: pendingClaim?.txHex,
    pendingClaimTxid: pendingClaim?.txid,
    pendingClaimFee: pendingClaim?.feeSat,
    pendingClaimAddress: pendingClaim?.address,
    pendingClaimFailedBroadcasts: refusedClaims,
  );

  /// The claimable row as the store holds it, with [claim] as its signed
  /// claim.
  void storedClaimIs(PendingClaim? Function() claim) =>
      when(() => storage.fetchUnique(any(), any())).thenAnswer(
        (_) async => chainModel(status: 'claimable', pendingClaim: claim()),
      );

  /// A store that answers what was last written to it, starting from the
  /// claimable row holding [claim].
  void storeStartsWith(PendingClaim claim) {
    SwapModel row = chainModel(status: 'claimable', pendingClaim: claim);
    when(() => storage.store(any())).thenAnswer((invocation) async {
      row = invocation.positionalArguments.first as SwapModel;
      stores.add(row);
    });
    when(() => storage.fetchUnique(any(), any())).thenAnswer((_) async => row);
  }

  int countedRefusals() => stores.whereType<ChainSwapModel>().fold(
    0,
    (most, row) => row.pendingClaimFailedBroadcasts > most
        ? row.pendingClaimFailedBroadcasts
        : most,
  );

  BoltzSwapRepository repo({
    int fastest = 50,
    bool customElectrum = false,
    int electrumServers = 1,
    ZeroConfPolicy zeroConf = const ZeroConfPolicy(),
    List<SwapWalletInfo> wallets = const [],
    NewAddressFor? newAddressFor,
  }) => BoltzSwapRepository(
    boltz: boltz,
    environment: NetworkEnv.mainnet,
    electrum: _PassthroughElectrum(
      custom: customElectrum,
      servers: electrumServers,
    ),
    lockupChain: lockupChain,
    newAddressFor: newAddressFor ?? (walletId) async => Ok('addr-of-$walletId'),
    walletTx: (txid, {required walletId}) async => walletTxs[txid],
    walletTxs: (walletId, {bool sync = false}) async =>
        sync && refreshedHistoryUnavailable ? null : walletTxs.values.toList(),
    fastestFee: ({
      required int txSize,
      required bool isLiquid,
      required NetworkEnv environment,
    }) async => fastest,
    wallets: ({required NetworkEnv environment}) async => wallets,
    zeroConf: () async => zeroConf,
    swapMasterKeySource: ({required NetworkEnv environment}) async =>
        const DerivedSwapMasterKey(
          walletFingerprint: 'f00dbabe',
          xprv: 'xprv',
          xpub: 'xpub',
          mnemonic: 'ab cd',
          fingerprint: 'cafe0001',
          environment: NetworkEnv.mainnet,
        ),
  );

  Swap chainSwap({
    String status = 'refundable',
    String? receiveTxid,
    String? refundTxid,
    String? sendTxid = 'lockup-txid',
    String? refundAddress = 'lq1refund',
    int? claimFees,
  }) => chainModel(
    status: status,
    receiveTxid: receiveTxid,
    refundTxid: refundTxid,
    sendTxid: sendTxid,
    refundAddress: refundAddress,
    claimFees: claimFees,
  ).toEntity();

  setUp(() {
    boltz = _MockBoltzDatasource();
    lockupChain = _FakeLockupChain();
    storage = _MockSwapStorage();
    when(() => boltz.environment).thenReturn(NetworkEnv.mainnet);
    walletTxs.clear();
    refreshedHistoryUnavailable = false;
    when(() => boltz.storage).thenReturn(storage);
    when(
      () => boltz.serverLockupSpenders(
        swapId: any(named: 'swapId'),
        swapType: any(named: 'swapType'),
        electrum: any(named: 'electrum'),
        counterpartyElectrum: any(named: 'counterpartyElectrum'),
      ),
    ).thenAnswer((_) async => []);
    when(() => storage.fetchUnique(any(), any()))
        .thenAnswer((_) async => chainModel());
    stores.clear();
    when(() => storage.store(any())).thenAnswer((inv) async {
      stores.add(inv.positionalArguments.first as SwapModel);
    });
    // The by-id write lock is a pass-through here: run the closure.
    when(() => storage.mutateAny<Swap>(any(), any(), any())).thenAnswer(
      (inv) => (inv.positionalArguments[2] as Future<Swap> Function())(),
    );
    when(() => storage.mutateAny<void>(any(), any(), any())).thenAnswer(
      (inv) => (inv.positionalArguments[2] as Future<void> Function())(),
    );
    when(() => storage.mutateAny<SwapModel>(any(), any(), any())).thenAnswer(
      (inv) => (inv.positionalArguments[2] as Future<SwapModel> Function())(),
    );
    when(
      () => boltz.getChainRefundTxSize(
        swapId: any(named: 'swapId'),
        refundAddress: any(named: 'refundAddress'),
        isCooperative: any(named: 'isCooperative'),
        counterpartyElectrum: any(named: 'counterpartyElectrum'),
        electrum: any(named: 'electrum'),
      ),
    ).thenAnswer((_) async => 200);
    when(() => boltz.unsubscribeToSwaps(any())).thenAnswer((_) {});
    when(() => boltz.subscribeToSwaps(any())).thenAnswer((_) {});
    when(
      () => storage.fetchByTxId(
        networks: any(named: 'networks'),
        txId: any(named: 'txId'),
      ),
    ).thenAnswer((_) async => null);
    when(
      () => storage.fetchAll(
        walletId: any(named: 'walletId'),
        networks: any(named: 'networks'),
      ),
    ).thenAnswer((_) async => []);
  });

  setUpAll(() {
    registerFallbackValue(NetworkEnv.mainnet);
    registerFallbackValue(BitcoinNetwork.mainnet);
    registerFallbackValue(<Network>{});
    registerFallbackValue(chainModel());
    registerFallbackValue(
      const ElectrumConnection(url: 'x', validateDomain: true, timeout: 5),
    );
    registerFallbackValue(SwapType.liquidToBitcoin);
    registerFallbackValue(LiquidNetwork.mainnet);
    registerFallbackValue(SwapDirection.liquidToBitcoin);
    registerFallbackValue(const frb.TxFee.relative(1));
    registerFallbackValue(
      const SwapMasterKeyModel(
        xprv: 'xprv',
        xpub: 'xpub',
        mnemonic: 'ab cd',
        fingerprint: '00000001',
        network: 'mainnet',
      ),
    );
    registerFallbackValue(
      const DerivedSwapMasterKey(
        walletFingerprint: '00000000',
        xprv: 'xprv',
        xpub: 'xpub',
        mnemonic: 'ab cd',
        fingerprint: '00000001',
        environment: NetworkEnv.mainnet,
      ),
    );
    Future<Swap> swapWrite() async => throw UnimplementedError();
    Future<void> voidWrite() async {}
    registerFallbackValue(swapWrite);
    registerFallbackValue(voidWrite);
  });

  group('settle on evidence', () {
    const invoice =
        'lnbc1pnwp2uqdpswejhy6tx090hxatzd4shy6twv40hqun9d9kkzem9yp6x2um5pp5238x9'
        'nhgqvmsncufuke8256r6rg04rzg2qs4e7mrx9chaqx3463ssp5qurswpc8qurswpc8qursw'
        'pc8qurswpc8qurswpc8qurswpc8qurs9qrsgqcqzyszy8d43nzfdv30dwg94qewenply4xj'
        'em57tgrztwjhw04jcgh57jxtsqskm4a8hqydnr8ehevsx70x0c6mmpaxqyhdvz7g927jh55'
        'mvcqwgxy2s';
    const preimage =
        '2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a2a';

    SwapModel paidSend() => SwapModel.lnSend(
      id: 'send-1',
      type: SwapType.liquidToLightning.name,
      status: 'paid',
      network: swapNetworkForType(
        SwapType.liquidToLightning,
        NetworkEnv.mainnet,
      ).persistenceCode,
      keyIndex: 0,
      creationTime: DateTime.now().millisecondsSinceEpoch,
      sendWalletId: 'w-liquid',
      invoice: invoice,
      paymentAddress: 'lq1lockup',
      paymentAmount: 1000,
      sendTxid: 'lockup-txid',
    );

    SwapModel directReceive({int? expectedOnchainAmount = 10000}) =>
        SwapModel.lnReceive(
          id: 'receive-1',
          type: SwapType.lightningToBitcoin.name,
          status: 'paid',
          network: swapNetworkForType(
            SwapType.lightningToBitcoin,
            NetworkEnv.mainnet,
          ).persistenceCode,
          keyIndex: 0,
          creationTime: DateTime.now().millisecondsSinceEpoch,
          receiveWalletId: 'w-btc',
          invoice: invoice,
          receiveTxid: 'direct-txid',
          wasDirectPayment: true,
          expectedOnchainAmount: expectedOnchainAmount,
          boltzFees: 25,
          lockupFees: 150,
          claimFees: 111,
        );

    void walletReceives(int sat) => walletTxs['direct-txid'] = SwapWalletTx(
      txId: 'direct-txid',
      isIncoming: true,
      receivedSat: sat,
    );

    Future<void> resolve(SwapModel model) async {
      when(() => storage.fetchUnique(any(), any()))
          .thenAnswer((_) async => stores.isEmpty ? model : stores.last);
      await repo().resolve(model.toEntity());
    }

    test('a send completes on a preimage proving the invoice paid and '
        'co-signs Boltz\'s claim at once', () async {
      when(() => boltz.getLbtcLnSwapPreimage(swapId: any(named: 'swapId')))
          .thenAnswer((_) async => preimage);
      when(() => boltz.coopSignLbtcSubmarineSwap(swapId: any(named: 'swapId')))
          .thenAnswer((_) async {});

      await resolve(paidSend());

      final stored = stores.whereType<LnSendSwapModel>().firstWhere(
        (s) => s.status == SwapStatus.completed.name,
      );
      expect(stored.preimage, preimage);
      verify(
        () => boltz.coopSignLbtcSubmarineSwap(swapId: any(named: 'swapId')),
      ).called(1);
    });

    test('a co-sign Boltz is not ready for still completes the send', () async {
      when(() => boltz.getLbtcLnSwapPreimage(swapId: any(named: 'swapId')))
          .thenAnswer((_) async => preimage);
      when(() => boltz.coopSignLbtcSubmarineSwap(swapId: any(named: 'swapId')))
          .thenThrow(BoltzApiException(kind: 'Http', message: 'not eligible'));

      await resolve(paidSend());

      expect(
        stores.whereType<LnSendSwapModel>().map((s) => s.status),
        contains(SwapStatus.completed.name),
      );
    });

    test('a preimage that does not prove payment completes nothing', () async {
      when(() => boltz.getLbtcLnSwapPreimage(swapId: any(named: 'swapId')))
          .thenAnswer((_) async => preimage.replaceFirst('2a', '2b'));

      await resolve(paidSend());

      verifyNever(() => storage.store(any()));
    });

    test('a direct payment of the expected amount completes once the wallet '
        'holds it', () async {
      walletReceives(10000 - 111);

      await resolve(directReceive());

      expect(stores.last.status, SwapStatus.completed.name);
    });

    test('a direct payment of more than expected completes', () async {
      walletReceives(12000);

      await resolve(directReceive());

      expect(stores.last.status, SwapStatus.completed.name);
    });

    test('a direct payment one sat short of expected stays paid', () async {
      walletReceives(10000 - 111 - 1);

      await resolve(directReceive());

      verifyNever(() => storage.store(any()));
    });

    test('a direct payment with no amount to hold it to stays paid', () async {
      final model = directReceive(expectedOnchainAmount: null);
      expect(model.toEntity().receieveAmount, lessThanOrEqualTo(0));
      walletReceives(12000);

      await resolve(model);

      verifyNever(() => storage.store(any()));
    });

    test(
      'a direct payment already recorded on another swap stays paid',
      () async {
        walletReceives(12000);
        final other = SwapModel.lnReceive(
          id: 'receive-2',
          type: SwapType.lightningToBitcoin.name,
          status: 'completed',
          network: swapNetworkForType(
            SwapType.lightningToBitcoin,
            NetworkEnv.mainnet,
          ).persistenceCode,
          keyIndex: 1,
          creationTime: DateTime.now().millisecondsSinceEpoch,
          receiveWalletId: 'w-btc',
          invoice: invoice,
          receiveTxid: 'direct-txid',
          wasDirectPayment: true,
        );
        when(
          () => storage.fetchAll(
            walletId: any(named: 'walletId'),
            networks: any(named: 'networks'),
          ),
        ).thenAnswer((_) async => [directReceive(), other]);

        await resolve(directReceive());

        verifyNever(() => storage.store(any()));
      },
    );

    test('a direct payment the wallet has not seen stays paid', () async {
      await resolve(directReceive());

      verifyNever(() => storage.store(any()));
    });

    SwapModel completedSend({String? refundTxid}) =>
        (paidSend() as LnSendSwapModel).copyWith(
          status: SwapStatus.completed.name,
          preimage: preimage,
          completionTime: DateTime.now().millisecondsSinceEpoch,
          refundTxid: refundTxid,
        );

    Future<void> coopSigning() =>
        boltz.coopSignLbtcSubmarineSwap(swapId: any(named: 'swapId'));

    test(
      'a send completed on its preimage still co-signs when Boltz asks, once',
      () async {
        when(coopSigning).thenAnswer((_) async {});
        final repository = repo();
        when(() => storage.fetchUnique(any(), any()))
            .thenAnswer((_) async => completedSend());

        await repository.resolve(completedSend().toEntity());
        await repository.resolve(completedSend().toEntity());

        verify(coopSigning).called(1);
      },
    );

    test('a late co-sign Boltz refuses leaves the send completed', () async {
      when(coopSigning)
          .thenThrow(BoltzApiException(kind: 'Http', message: 'not eligible'));
      when(() => storage.fetchUnique(any(), any()))
          .thenAnswer((_) async => completedSend());

      final result = await repo().resolve(completedSend().toEntity());

      expect(
        result,
        isA<Ok<Swap, SwapsFailure>>().having(
          (r) => r.value.status,
          'status',
          SwapStatus.completed,
        ),
      );
    });

    test('co-signing a send already completed keeps its record', () async {
      when(coopSigning).thenAnswer((_) async {});
      final send = completedSend();
      when(() => storage.fetchUnique(any(), any()))
          .thenAnswer((_) async => send);

      await repo().coopSign(send.toEntity());

      verify(coopSigning).called(1);
      verifyNever(() => storage.store(any()));
    });

    test('a refunded send is never co-signed', () async {
      when(() => storage.fetchUnique(any(), any()))
          .thenAnswer((_) async => completedSend(refundTxid: 'refund'));

      await repo().resolve(completedSend(refundTxid: 'refund').toEntity());

      verifyNever(coopSigning);
    });

    test('a co-sign never stores a preimage that proves nothing', () async {
      when(() => boltz.getLbtcLnSwapPreimage(swapId: any(named: 'swapId')))
          .thenAnswer((_) async => preimage.replaceFirst('2a', '2b'));
      final send = paidSend();
      when(() => storage.fetchUnique(any(), any()))
          .thenAnswer((_) async => send);

      await expectLater(
        repo().coopSign(send.toEntity()),
        throwsA(isA<SwapsException>()),
      );

      verifyNever(() => storage.store(any()));
    });
  });

  group('rescue merge', () {
    test('a rescued swap keeps the claim and status the row recorded', () {
      final merged = mergeRescuedSwap(
        chainModel(status: 'completed', receiveTxid: 'claim-txid'),
        chainModel(status: 'refundable', sendTxid: 'lockup-txid'),
      ) as ChainSwapModel;

      expect(merged.receiveTxid, 'claim-txid');
      expect(merged.status, 'completed');
    });

    test('a rescue fills what the row never recorded', () {
      final merged = mergeRescuedSwap(
        chainModel(status: 'pending', sendTxid: null),
        chainModel(status: 'refundable', sendTxid: 'lockup-txid'),
      ) as ChainSwapModel;

      expect(merged.sendTxid, 'lockup-txid');
      expect(merged.status, 'refundable');
    });

    test('a pending lockup survives the rescue', () {
      final merged = mergeRescuedSwap(
        chainModel(
          status: 'pending',
          sendTxid: null,
          pendingLockupTx: 'signed',
          pendingLockupTxid: 'pend',
        ),
        chainModel(status: 'refundable', sendTxid: null),
      ) as ChainSwapModel;

      expect(merged.pendingLockupTx, 'signed');
    });

    test('a swap whose preimage may be out keeps its status through a '
        'rescue', () {
      const claim = PendingClaim(
        txHex: 'signed-claim',
        txid: 'claim-txid',
        feeSat: 700,
        address: 'bc1qclaim',
      );
      final merged = mergeRescuedSwap(
        chainModel(status: 'claimable', pendingClaim: claim),
        chainModel(status: 'refundable'),
      );

      expect(merged.status, 'claimable');
    });

    test('the fees and the receiving wallet a stored swap holds survive a '
        'rescue that does not carry them', () {
      final merged = mergeRescuedSwap(
        chainModel(status: 'refundable', claimFees: 111),
        (chainModel(status: 'refundable') as ChainSwapModel).copyWith(
          receiveWalletId: null,
          claimFees: null,
        ),
      ) as ChainSwapModel;

      expect(merged.claimFees, 111);
      expect(merged.receiveWalletId, 'w-btc');
    });

    test('a signed claim and its mark survive the rescue', () {
      const claim = PendingClaim(
        txHex: 'signed-claim',
        txid: 'claim-txid',
        feeSat: 700,
        address: 'bc1qclaim',
      );
      final merged = mergeRescuedSwap(
        chainModel(status: 'claimable', pendingClaim: claim),
        chainModel(status: 'claimable'),
      );

      expect((merged.toEntity() as ChainSwap).pendingClaim, claim);
      expect((merged as ChainSwapModel).preimageSent, isTrue);
    });
  });

  group('rescue', () {
    final claimToLiquid = RestoredSwap(
      id: 'restored-1',
      kind: RestoredSwapKind.crossChain,
      status: SwapStatus.pending,
      recoverable: true,
      amountSat: 100000,
      createdAt: DateTime(2026, 7),
      fromAsset: 'BTC',
      toAsset: 'L-BTC',
    );
    const wallets = [
      SwapWalletInfo(id: 'w-btc', isLiquid: false, isDefault: true),
      SwapWalletInfo(id: 'w-liquid', isLiquid: true, isDefault: true),
    ];

    test('refuses a wallet on the other side of the swap', () async {
      final result = await repo(wallets: wallets)
          .rescue(claimToLiquid, walletId: 'w-btc');

      expect(result, isA<Err<Swap, SwapsFailure>>());
      verifyNever(() => storage.store(any()));
    });

    test('refuses a wallet it does not know', () async {
      final result = await repo(wallets: wallets)
          .rescue(claimToLiquid, walletId: 'w-gone');

      expect(result, isA<Err<Swap, SwapsFailure>>());
      verifyNever(() => storage.store(any()));
    });
  });

  group('pending lockup', () {
    SwapModel pending({
      String status = 'pending',
      String? txid = 'pend-txid',
      SwapType type = SwapType.bitcoinToLiquid,
    }) => chainModel(
      status: status,
      sendTxid: null,
      pendingLockupTx: 'signed-pset',
      pendingLockupTxid: txid,
      type: type,
    );

    ChainSwapModel stored() => stores.last as ChainSwapModel;

    Future<void> resolve(SwapModel model) async {
      when(() => storage.fetchUnique(any(), any()))
          .thenAnswer((_) async => model);
      await repo().resolvePendingLockup(model.toEntity());
    }

    test('a txid our servers know is recorded without a rebroadcast', () async {
      lockupChain.known = true;

      await resolve(pending());

      expect(stored().sendTxid, 'pend-txid');
      expect(stored().pendingLockupTx, isNull);
      expect(lockupChain.broadcasts, isEmpty);
    });

    test(
      'a failed swap is never funded fresh when the lockup never went out',
      () async {
        lockupChain.known = false;

        await resolve(pending(status: 'expired'));

        expect(stored().sendTxid, isNull);
        expect(stored().pendingLockupTx, isNull);
        expect(lockupChain.broadcasts, isEmpty);
      },
    );

    test(
      'an unseen lockup is rebroadcast as the identical transaction',
      () async {
        lockupChain
          ..known = false
          ..outcome = const LockupAccepted('pend-txid');

        await resolve(pending());

        expect(lockupChain.broadcasts, ['signed-pset']);
        expect(stored().sendTxid, 'pend-txid');
      },
    );

    test('a node rejection drops the pending lockup', () async {
      lockupChain
        ..known = false
        ..outcome = const LockupRejected();

      await resolve(pending());

      expect(stored().pendingLockupTx, isNull);
      expect(stored().sendTxid, isNull);
    });

    test('an unclear answer keeps it pending', () async {
      lockupChain.outcome = const LockupOutcomeUnknown();

      await resolve(pending());

      verifyNever(() => storage.store(any()));
    });

    test('a Liquid lockup already in chain waits for its txid', () async {
      lockupChain.outcome = const LockupAlreadyInChain();

      await resolve(pending(txid: null, type: SwapType.liquidToBitcoin));

      verifyNever(() => storage.store(any()));
    });

    test('a Liquid lockup our server confirms is recorded', () async {
      lockupChain.known = true;

      await resolve(pending(type: SwapType.liquidToBitcoin));

      expect(stored().sendTxid, 'pend-txid');
      expect(lockupChain.broadcasts, isEmpty);
    });

    test('a failed Liquid swap is never funded fresh either', () async {
      lockupChain.known = false;

      await resolve(pending(status: 'expired', type: SwapType.liquidToBitcoin));

      expect(stored().pendingLockupTx, isNull);
      expect(lockupChain.broadcasts, isEmpty);
    });

    test('a lockup without a computed txid is rebroadcast', () async {
      lockupChain.outcome = const LockupOutcomeUnknown();

      await resolve(
        pending(status: 'expired', txid: null, type: SwapType.liquidToBitcoin),
      );

      expect(lockupChain.broadcasts, ['signed-pset']);
      verifyNever(() => storage.store(any()));
    });

    test('a swap that records a lockup refuses another', () async {
      when(() => storage.fetchUnique(any(), any()))
          .thenAnswer((_) async => chainModel());

      final result = await repo().recordPendingLockup(
        swapId: 'D5gdAL9UI29W',
        signedTx: 'other',
      );

      expect(result, isA<Err<Swap, SwapsFailure>>());
      verifyNever(() => storage.store(any()));
    });

    test('a lockup being confirmed refuses a different one', () async {
      when(() => storage.fetchUnique(any(), any()))
          .thenAnswer((_) async => pending());

      final result = await repo().recordPendingLockup(
        swapId: 'D5gdAL9UI29W',
        signedTx: 'other',
      );

      expect(result, isA<Err<Swap, SwapsFailure>>());
      verifyNever(() => storage.store(any()));
    });

    test('the first recorded lockup is never replaced', () async {
      await repo().markLockupBroadcast(
        swapId: 'D5gdAL9UI29W',
        txid: 'second-lockup',
      );

      expect(stored().sendTxid, 'lockup-txid');
    });
  });

  group('checkServer', () {
    test('asks the server for fresh fees every time', () async {
      when(() => boltz.updateFees(swapType: any(named: 'swapType')))
          .thenAnswer((_) async {});

      expect(
        await repo(fastest: 1).checkServer(),
        isA<Ok<void, SwapsFailure>>(),
      );
      expect(
        await repo(fastest: 1).checkServer(),
        isA<Ok<void, SwapsFailure>>(),
      );

      verify(() => boltz.updateFees(swapType: SwapType.bitcoinToLightning))
          .called(2);
    });

    test(
      'a refused request is a rejection, a server error a network failure',
      () async {
        when(() => boltz.updateFees(swapType: any(named: 'swapType')))
            .thenThrow(
              BoltzApiException(
                kind: 'HTTPStatusNotSuccess',
                statusCode: 401,
                message: 'HTTP Status Not Success: 401 Unauthorized, ',
              ),
            );
        expect(
          (await repo(fastest: 1).checkServer()),
          isA<Err<void, SwapsFailure>>().having(
            (result) => result.failure,
            'failure',
            isA<SwapsBoltzRejectedFailure>(),
          ),
        );

        when(() => boltz.updateFees(swapType: any(named: 'swapType')))
            .thenThrow(
              BoltzApiException(
                kind: 'HTTPStatusNotSuccess',
                statusCode: 503,
                message: 'HTTP Status Not Success: 503 Service Unavailable, ',
              ),
            );
        expect(
          (await repo(fastest: 1).checkServer()),
          isA<Err<void, SwapsFailure>>().having(
            (result) => result.failure,
            'failure',
            isA<SwapsNetworkFailure>(),
          ),
        );
      },
    );
  });

  group('claim', () {
    final signedClaim = PendingClaim(
      txHex: 'claim-hex',
      txid: 'claim-txid',
      feeSat: 900,
      address: 'bc1qclaim',
    );

    void stubClaimBroadcast() {
      when(
        () => boltz.claimLbtcToBtcChainSwap(
          swapId: any(named: 'swapId'),
          claimBitcoinAddress: any(named: 'claimBitcoinAddress'),
          fee: any(named: 'fee'),
          tryCooperate: any(named: 'tryCooperate'),
          acceptZeroConf: any(named: 'acceptZeroConf'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenAnswer((_) async => signedClaim);
      when(
        () => boltz.broadcastChainSwapClaim(
          swapId: any(named: 'swapId'),
          signedTxHex: any(named: 'signedTxHex'),
          broadcastViaBoltz: any(named: 'broadcastViaBoltz'),
          electrum: any(named: 'electrum'),
        ),
      ).thenAnswer((_) async => 'claim-txid');
    }

    frb.TxFee claimedFee() =>
        verify(
              () => boltz.claimLbtcToBtcChainSwap(
                swapId: any(named: 'swapId'),
                claimBitcoinAddress: any(named: 'claimBitcoinAddress'),
                fee: captureAny(named: 'fee'),
                tryCooperate: any(named: 'tryCooperate'),
                acceptZeroConf: any(named: 'acceptZeroConf'),
                counterpartyElectrum: any(named: 'counterpartyElectrum'),
                electrum: any(named: 'electrum'),
              ),
            ).captured.single
            as frb.TxFee;

    group('a lockup the provider reported', () {
      SwapModel liquidReceive() => SwapModel.lnReceive(
        id: 'receive-l',
        type: SwapType.lightningToLiquid.name,
        status: 'claimable',
        network: swapNetworkForType(
          SwapType.lightningToLiquid,
          NetworkEnv.mainnet,
        ).persistenceCode,
        keyIndex: 0,
        creationTime: DateTime.now().millisecondsSinceEpoch,
        receiveWalletId: 'w-liquid',
        invoice: 'lnbc1',
        expectedOnchainAmount: 10000,
        boltzFees: 25,
        lockupFees: 150,
        claimFees: 111,
      );

      final calls = <String>[];

      setUp(() {
        calls.clear();
        when(() => storage.fetchUnique(any(), any()))
            .thenAnswer((_) async => liquidReceive());
        when(
          () => boltz.getLbtcLnClaimTxSize(
            swapId: any(named: 'swapId'),
            isCooperative: any(named: 'isCooperative'),
            electrum: any(named: 'electrum'),
          ),
        ).thenAnswer((_) async {
          calls.add('size');
          return 1000;
        });
        when(
          () => boltz.claimLBtcReverseSwap(
            swapId: any(named: 'swapId'),
            claimAddress: any(named: 'claimAddress'),
            fee: any(named: 'fee'),
            tryCooperate: any(named: 'tryCooperate'),
            acceptZeroConf: any(named: 'acceptZeroConf'),
            electrum: any(named: 'electrum'),
          ),
        ).thenAnswer(
          (_) async => PendingClaim(
            txHex: 'claim-hex',
            txid: 'claim-txid',
            feeSat: 100,
            address: 'addr-of-w-liquid',
          ),
        );
      });

      void broadcasts({bool refuseLockup = false, Object? lockupError}) {
        when(
          () => boltz.relayServerLockup(
            swapId: any(named: 'swapId'),
            lockupHex: any(named: 'lockupHex'),
            electrum: any(named: 'electrum'),
          ),
        ).thenAnswer((invocation) async {
          calls.add('own:${invocation.namedArguments[#lockupHex]}');
          if (lockupError != null) throw lockupError;
          if (refuseLockup) {
            throw BoltzApiException(
              kind: 'LockupMismatch',
              message: 'The reported transaction does not pay this swap',
            );
          }
          return 'lockup-txid';
        });
        when(
          () => boltz.broadcastLbtcLnSwap(
            swapId: any(named: 'swapId'),
            signedTxHex: any(named: 'signedTxHex'),
            broadcastViaBoltz: any(named: 'broadcastViaBoltz'),
            electrum: any(named: 'electrum'),
          ),
        ).thenAnswer((invocation) async {
          final hex = invocation.namedArguments[#signedTxHex] as String;
          final viaProvider =
              invocation.namedArguments[#broadcastViaBoltz] as bool;
          calls.add(viaProvider ? 'provider:$hex' : 'own:$hex');
          return 'claim-txid';
        });
      }

      test('is handed to the user\'s own server before the claim', () async {
        when(() => boltz.serverLockupHex('receive-l')).thenReturn('lockup-hex');
        broadcasts();

        final result = await repo().claim(liquidReceive().toEntity());

        expect(result, isA<Ok<String, SwapsFailure>>());
        expect(calls.first, 'own:lockup-hex');
        expect(calls, contains('size'));
        expect(calls.last, 'own:claim-hex');
      });

      test('a server that refuses it does not stop the claim', () async {
        when(() => boltz.serverLockupHex('receive-l')).thenReturn('lockup-hex');
        broadcasts(refuseLockup: true);

        final result = await repo().claim(liquidReceive().toEntity());

        expect(result, isA<Ok<String, SwapsFailure>>());
        expect(calls.last, 'own:claim-hex');
      });

      test('a server that cannot be reached fails the attempt', () async {
        when(() => boltz.serverLockupHex('receive-l')).thenReturn('lockup-hex');
        broadcasts(
          lockupError: BoltzApiException(
            kind: 'Electrum',
            message: 'connection refused',
          ),
        );

        await expectLater(
          repo().claim(liquidReceive().toEntity()),
          throwsA(isA<SwapsException>()),
        );
        expect(calls, isNot(contains('own:claim-hex')));
      });

      test('without one, only the claim is broadcast', () async {
        when(() => boltz.serverLockupHex('receive-l')).thenReturn(null);
        broadcasts();

        final result = await repo().claim(liquidReceive().toEntity());

        expect(result, isA<Ok<String, SwapsFailure>>());
        expect(calls.where((call) => call.contains('lockup')), isEmpty);
      });
    });

    test('pays the live fee over the stored creation-time quote', () async {
      when(
        () => boltz.getChainClaimTxSize(
          swapId: any(named: 'swapId'),
          claimAddress: any(named: 'claimAddress'),
          isCooperative: any(named: 'isCooperative'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenAnswer((_) async => 200);
      stubClaimBroadcast();

      final txid = await repo(fastest: 900)
          .claim(chainSwap(status: 'claimable', claimFees: 300));

      expect(
        txid,
        isA<Ok<String, SwapsFailure>>().having(
          (result) => result.value,
          'txid',
          'claim-txid',
        ),
      );
      expect(claimedFee(), const frb.TxFee.relative(900 / 200));
    });

    void stubSizes({required int cooperative, required int scriptPath}) =>
        when(
          () => boltz.getChainClaimTxSize(
            swapId: any(named: 'swapId'),
            claimAddress: any(named: 'claimAddress'),
            isCooperative: any(named: 'isCooperative'),
            counterpartyElectrum: any(named: 'counterpartyElectrum'),
            electrum: any(named: 'electrum'),
          ),
        ).thenAnswer(
          (invocation) async =>
              invocation.namedArguments[#isCooperative] == true
              ? cooperative
              : scriptPath,
        );

    test(
      'a quoted claim fee that covers the script-path claim is paid as it '
      'stands, so the recipient gets the exact amount on either path',
      () async {
        stubSizes(cooperative: 100, scriptPath: 140);
        stubClaimBroadcast();

        await repo(fastest: 100)
            .claim(chainSwap(status: 'claimable', claimFees: 150));

        expect(claimedFee(), frb.TxFee.absolute(BigInt.from(150)));
      },
    );

    test('a quoted claim fee that only covers the cooperative claim is paid '
        'as a rate: exact when Boltz co-signs', () async {
      stubSizes(cooperative: 100, scriptPath: 140);
      stubClaimBroadcast();

      await repo(fastest: 100)
          .claim(chainSwap(status: 'claimable', claimFees: 111));

      expect(claimedFee(), const frb.TxFee.relative(110.5 / 100));
    });

    test('a quoted claim fee under the relay minimum is ignored', () async {
      stubSizes(cooperative: 100, scriptPath: 140);
      stubClaimBroadcast();

      await repo(fastest: 100)
          .claim(chainSwap(status: 'claimable', claimFees: 60));

      expect(claimedFee(), const frb.TxFee.relative(140 / 140));
    });

    test('a quoted claim fee above twice the live rate is ignored: the claim '
        'pays the live rate', () async {
      stubSizes(cooperative: 100, scriptPath: 140);
      stubClaimBroadcast();

      await repo(fastest: 100)
          .claim(chainSwap(status: 'claimable', claimFees: 90000));

      expect(claimedFee(), const frb.TxFee.relative(140 / 140));
    });

    test('a cooperative claim that cannot be sized is still claimed, at the '
        'live rate', () async {
      when(
        () => boltz.getChainClaimTxSize(
          swapId: any(named: 'swapId'),
          claimAddress: any(named: 'claimAddress'),
          isCooperative: any(named: 'isCooperative'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenAnswer((invocation) async {
        if (invocation.namedArguments[#isCooperative] == true) {
          throw Exception('no cooperative size');
        }
        return 140;
      });
      stubClaimBroadcast();

      final result = await repo(fastest: 100)
          .claim(chainSwap(status: 'claimable', claimFees: 111));

      expect(result, isA<Ok<String, SwapsFailure>>());
      expect(claimedFee(), const frb.TxFee.relative(140 / 140));
    });

    test('the user\'s own retry never sizes the cooperative claim', () async {
      stubSizes(cooperative: 100, scriptPath: 140);
      stubClaimBroadcast();

      await repo(fastest: 100).claim(
        chainSwap(status: 'claimable', claimFees: 111),
        scriptPathOnly: true,
      );

      expect(claimedFee(), const frb.TxFee.relative(140 / 140));
      verifyNever(
        () => boltz.getChainClaimTxSize(
          swapId: any(named: 'swapId'),
          claimAddress: any(named: 'claimAddress'),
          isCooperative: true,
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      );
    });

    group('a stored signed claim', () {
      const stored = PendingClaim(
        txHex: 'stored-hex',
        txid: 'stored-txid',
        feeSat: 700,
        address: 'bc1qstored',
      );

      void stubClaimTxSize() => when(
        () => boltz.getChainClaimTxSize(
          swapId: any(named: 'swapId'),
          claimAddress: any(named: 'claimAddress'),
          isCooperative: any(named: 'isCooperative'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenAnswer((_) async => 300);

      void stubOutspends() => when(
        () => boltz.checkLockupOutspends(
          swapId: any(named: 'swapId'),
          swapType: any(named: 'swapType'),
          network: any(named: 'network'),
          swapDirection: any(named: 'swapDirection'),
          isClaim: any(named: 'isClaim'),
        ),
      ).thenAnswer((_) async => []);

      void verifyNeverSigned() => verifyNever(
        () => boltz.claimLbtcToBtcChainSwap(
          swapId: any(named: 'swapId'),
          claimBitcoinAddress: any(named: 'claimBitcoinAddress'),
          fee: any(named: 'fee'),
          tryCooperate: any(named: 'tryCooperate'),
          acceptZeroConf: any(named: 'acceptZeroConf'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      );

      test('is broadcast as is, recorded, then dropped', () async {
        storedClaimIs(() => stored);
        when(
          () => boltz.broadcastChainSwapClaim(
            swapId: any(named: 'swapId'),
            signedTxHex: 'stored-hex',
            broadcastViaBoltz: false,
            electrum: any(named: 'electrum'),
          ),
        ).thenAnswer((_) async => 'stored-txid');

        final result = await repo(fastest: 600)
            .claim(chainSwap(status: 'claimable'));

        expect((result as Ok<String, SwapsFailure>).value, 'stored-txid');
        verifyNeverSigned();
        final completed = stores.last as ChainSwapModel;
        expect(completed.status, SwapStatus.completed.name);
        expect(completed.receiveTxid, 'stored-txid');
        expect(completed.receiveAddress, 'bc1qstored');
        expect(completed.claimFees, 700);
        expect((stores.last as ChainSwapModel).pendingClaimTx, isNull);
      });

      test('is broadcast again by the zero-Boltz retry', () async {
        storedClaimIs(() => stored);
        when(
          () => boltz.broadcastChainSwapClaim(
            swapId: any(named: 'swapId'),
            signedTxHex: 'stored-hex',
            broadcastViaBoltz: false,
            electrum: any(named: 'electrum'),
          ),
        ).thenAnswer((_) async => 'stored-txid');

        final result = await repo(fastest: 600)
            .claim(chainSwap(status: 'claimable'), scriptPathOnly: true);

        expect((result as Ok<String, SwapsFailure>).value, 'stored-txid');
        verifyNeverSigned();
      });

      test('that the node already holds and the user\'s own server shows is '
          'recorded under its txid', () async {
        lockupChain.known = true;
        storedClaimIs(() => stored);
        when(
          () => boltz.broadcastChainSwapClaim(
            swapId: any(named: 'swapId'),
            signedTxHex: any(named: 'signedTxHex'),
            broadcastViaBoltz: any(named: 'broadcastViaBoltz'),
            electrum: any(named: 'electrum'),
          ),
        ).thenThrow(
          BoltzApiException(
            kind: 'Protocol',
            message: 'sendrawtransaction RPC error: txn-already-in-mempool',
          ),
        );

        final result = await repo(fastest: 600)
            .claim(chainSwap(status: 'claimable'));

        expect((result as Ok<String, SwapsFailure>).value, 'stored-txid');
        verifyNeverSigned();
        expect((stores.last as ChainSwapModel).pendingClaimTx, isNull);
      });

      test('whose broadcast fails is kept and never signed again', () async {
        stubOutspends();
        storedClaimIs(() => stored);
        when(
          () => boltz.broadcastChainSwapClaim(
            swapId: any(named: 'swapId'),
            signedTxHex: any(named: 'signedTxHex'),
            broadcastViaBoltz: any(named: 'broadcastViaBoltz'),
            electrum: any(named: 'electrum'),
          ),
        ).thenThrow(Exception('broadcast rejected'));

        await expectLater(
          repo(fastest: 600).claim(chainSwap(status: 'claimable')),
          throwsA(isA<SwapsException>()),
        );

        verifyNeverSigned();
        expect(
          stores.where((row) => row.status == SwapStatus.completed.name),
          isEmpty,
        );
      });

      void stubBroadcastFails(String kind, String message) => when(
        () => boltz.broadcastChainSwapClaim(
          swapId: any(named: 'swapId'),
          signedTxHex: any(named: 'signedTxHex'),
          broadcastViaBoltz: any(named: 'broadcastViaBoltz'),
          electrum: any(named: 'electrum'),
        ),
      ).thenThrow(BoltzApiException(kind: kind, message: message));

      test('that the node refuses is replaced by a new one signed at the '
          'live fee and broadcast', () async {
        stubOutspends();
        stubClaimTxSize();
        storeStartsWith(stored);
        when(
          () => boltz.claimLbtcToBtcChainSwap(
            swapId: any(named: 'swapId'),
            claimBitcoinAddress: any(named: 'claimBitcoinAddress'),
            fee: any(named: 'fee'),
            tryCooperate: any(named: 'tryCooperate'),
            acceptZeroConf: any(named: 'acceptZeroConf'),
            counterpartyElectrum: any(named: 'counterpartyElectrum'),
            electrum: any(named: 'electrum'),
          ),
        ).thenAnswer((_) async => signedClaim);
        when(
          () => boltz.broadcastChainSwapClaim(
            swapId: any(named: 'swapId'),
            signedTxHex: any(named: 'signedTxHex'),
            broadcastViaBoltz: any(named: 'broadcastViaBoltz'),
            electrum: any(named: 'electrum'),
          ),
        ).thenAnswer((invocation) async {
          if (invocation.namedArguments[#signedTxHex] == stored.txHex) {
            throw BoltzApiException(
              kind: 'BroadcastRejected',
              message: 'Electrum(Protocol(String("min relay fee not met")))',
            );
          }
          return signedClaim.txid;
        });

        final result = await repo(fastest: 600)
            .claim(chainSwap(status: 'claimable'));

        expect((result as Ok<String, SwapsFailure>).value, signedClaim.txid);
        expect(countedRefusals(), 1);
        expect((stores.last as ChainSwapModel).pendingClaimTx, isNull);
        expect(claimedFee(), const frb.TxFee.relative(600 / 300));
      });

      test('that the node refuses again after a new one was signed is left '
          'for the next attempt', () async {
        stubOutspends();
        stubClaimTxSize();
        storeStartsWith(stored);
        when(
          () => boltz.claimLbtcToBtcChainSwap(
            swapId: any(named: 'swapId'),
            claimBitcoinAddress: any(named: 'claimBitcoinAddress'),
            fee: any(named: 'fee'),
            tryCooperate: any(named: 'tryCooperate'),
            acceptZeroConf: any(named: 'acceptZeroConf'),
            counterpartyElectrum: any(named: 'counterpartyElectrum'),
            electrum: any(named: 'electrum'),
          ),
        ).thenAnswer((_) async => signedClaim);
        stubBroadcastFails(
          'BroadcastRejected',
          'Electrum(Protocol(String("min relay fee not met")))',
        );

        await expectLater(
          repo(fastest: 600).claim(chainSwap(status: 'claimable')),
          throwsA(isA<SwapsException>()),
        );
        expect(countedRefusals(), 2);
        verify(
          () => boltz.broadcastChainSwapClaim(
            swapId: any(named: 'swapId'),
            signedTxHex: any(named: 'signedTxHex'),
            broadcastViaBoltz: any(named: 'broadcastViaBoltz'),
            electrum: any(named: 'electrum'),
          ),
        ).called(2);
      });

      test('on the real swaps table, a claim nodes refused twice before is '
          'replaced, broadcast and recorded', () async {
        final db = BoltzSwapsDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final table = SwapStorage(
          rows: DriftSwapRowStore(db),
          secrets: ReproKeychainBackend().capability,
        );
        when(() => boltz.storage).thenReturn(table);
        final start = chainModel(
          status: 'claimable',
          pendingClaim: stored,
          refusedClaims: 2,
        );
        final network = start.networkObject;
        await table.store(start);
        stubOutspends();
        stubClaimTxSize();
        when(
          () => boltz.claimLbtcToBtcChainSwap(
            swapId: any(named: 'swapId'),
            claimBitcoinAddress: any(named: 'claimBitcoinAddress'),
            fee: any(named: 'fee'),
            tryCooperate: any(named: 'tryCooperate'),
            acceptZeroConf: any(named: 'acceptZeroConf'),
            counterpartyElectrum: any(named: 'counterpartyElectrum'),
            electrum: any(named: 'electrum'),
          ),
        ).thenAnswer((_) async {
          await table.mutate(network, start.id, () async {
            final row = await table.fetchUnique({network}, start.id);
            final swap = row!.toEntity() as ChainSwap;
            await table.store(
              SwapModel.fromEntity(
                swap.copyWith(preimageSent: true, pendingClaim: signedClaim),
              ),
            );
          });
          return signedClaim;
        });
        when(
          () => boltz.broadcastChainSwapClaim(
            swapId: any(named: 'swapId'),
            signedTxHex: any(named: 'signedTxHex'),
            broadcastViaBoltz: any(named: 'broadcastViaBoltz'),
            electrum: any(named: 'electrum'),
          ),
        ).thenAnswer((invocation) async {
          if (invocation.namedArguments[#signedTxHex] == stored.txHex) {
            throw BoltzApiException(
              kind: 'BroadcastRejected',
              message: 'Electrum(Protocol(String("min relay fee not met")))',
            );
          }
          return signedClaim.txid;
        });

        final result = await repo(fastest: 600)
            .claim(chainSwap(status: 'claimable'));

        expect((result as Ok<String, SwapsFailure>).value, signedClaim.txid);
        final row =
            await table.fetchUnique({network}, start.id) as ChainSwapModel;
        expect(row.status, SwapStatus.completed.name);
        expect(row.receiveTxid, signedClaim.txid);
        expect(row.pendingClaimTx, isNull);
        expect(row.pendingClaimFailedBroadcasts, 0);
        expect(row.preimageSent, isTrue);
      });

      test('that no server takes is kept and counts no refusal', () async {
        stubOutspends();
        storedClaimIs(() => stored);
        stubBroadcastFails('Electrum', 'Electrum(IOError(connection refused))');

        await expectLater(
          repo(fastest: 600).claim(chainSwap(status: 'claimable')),
          throwsA(isA<SwapsException>()),
        );
        expect(countedRefusals(), 0);
      });

      test(
        'refused many times before is still broadcast by the engine',
        () async {
          when(() => storage.fetchUnique(any(), any())).thenAnswer(
            (_) async => chainModel(
              status: 'claimable',
              pendingClaim: stored,
              refusedClaims: 5,
            ),
          );
          when(
            () => boltz.broadcastChainSwapClaim(
              swapId: any(named: 'swapId'),
              signedTxHex: any(named: 'signedTxHex'),
              broadcastViaBoltz: any(named: 'broadcastViaBoltz'),
              electrum: any(named: 'electrum'),
            ),
          ).thenAnswer((_) async => stored.txid);

          final result = await repo(fastest: 600)
              .claim(chainSwap(status: 'claimable'));

          expect((result as Ok<String, SwapsFailure>).value, stored.txid);
        },
      );

      void stubSpenders(List<LockupSpender> spenders) => when(
        () => boltz.serverLockupSpenders(
          swapId: any(named: 'swapId'),
          swapType: any(named: 'swapType'),
          electrum: any(named: 'electrum'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
        ),
      ).thenAnswer((_) async => spenders);

      void stubRefused() => stubBroadcastFails(
        'BroadcastRejected',
        'Electrum(Protocol(String("bad-txns-inputs-missingorspent")))',
      );

      group('settled on what spends Boltz\'s lockup:', () {
        test('our own confirmed claim records the swap as claimed', () async {
          stubOutspends();
          storedClaimIs(() => stored);
          stubRefused();
          stubSpenders([(txid: 'stored-txid', confirmed: true)]);

          final result = await repo(fastest: 600)
              .claim(chainSwap(status: 'claimable'));

          expect((result as Ok<String, SwapsFailure>).value, 'stored-txid');
          final recorded = stores.last as ChainSwapModel;
          expect(recorded.status, SwapStatus.completed.name);
          expect(recorded.receiveTxid, 'stored-txid');
          expect(recorded.pendingClaimTx, isNull);
          expect(countedRefusals(), 0);
        });

        test('a confirmed spender that is not ours ends a chain swap in the '
            'refund of our lockup', () async {
          stubOutspends();
          storedClaimIs(() => stored);
          stubRefused();
          stubSpenders([(txid: 'boltz-refund', confirmed: true)]);

          final result = await repo(fastest: 600)
              .claim(chainSwap(status: 'claimable'));

          expect(
            (result as Err<String, SwapsFailure>).failure,
            isA<SwapsServerLockupSpentFailure>(),
          );
          final ended = stores.last as ChainSwapModel;
          expect(ended.status, SwapStatus.refundable.name);
          expect(ended.pendingClaimTx, isNull);
          expect(ended.preimageSent, isTrue);
          expect(countedRefusals(), 0);
        });

        test('with nothing of ours locked, a confirmed spender that is not '
            'ours ends the swap as failed', () async {
          stubOutspends();
          when(() => storage.fetchUnique(any(), any())).thenAnswer(
            (_) async => chainModel(
              status: 'claimable',
              sendTxid: null,
              pendingClaim: stored,
            ),
          );
          stubRefused();
          stubSpenders([(txid: 'boltz-refund', confirmed: true)]);

          await repo(fastest: 600).claim(chainSwap(status: 'claimable'));

          expect(stores.last.status, SwapStatus.failed.name);
        });

        test('an unconfirmed spender ends nothing: the refusal is counted '
            'and the claim kept', () async {
          stubOutspends();
          storedClaimIs(() => stored);
          stubRefused();
          stubSpenders([(txid: 'boltz-refund', confirmed: false)]);

          await expectLater(
            repo(fastest: 600).claim(chainSwap(status: 'claimable')),
            throwsA(isA<SwapsException>()),
          );

          expect(countedRefusals(), 1);
          expect(
            stores.where((row) => row.status != SwapStatus.claimable.name),
            isEmpty,
          );
        });

        test('spenders that cannot be read end nothing', () async {
          stubOutspends();
          storedClaimIs(() => stored);
          stubRefused();
          when(
            () => boltz.serverLockupSpenders(
              swapId: any(named: 'swapId'),
              swapType: any(named: 'swapType'),
              electrum: any(named: 'electrum'),
              counterpartyElectrum: any(named: 'counterpartyElectrum'),
            ),
          ).thenThrow(BoltzApiException(kind: 'Electrum', message: 'down'));

          await expectLater(
            repo(fastest: 600).claim(chainSwap(status: 'claimable')),
            throwsA(isA<SwapsException>()),
          );

          expect(countedRefusals(), 1);
          expect(
            stores.where((row) => row.status != SwapStatus.claimable.name),
            isEmpty,
          );
        });

        test('a wallet that cannot be synced ends nothing', () async {
          stubOutspends();
          refreshedHistoryUnavailable = true;
          storedClaimIs(() => stored);
          stubRefused();
          stubSpenders([(txid: 'boltz-refund', confirmed: true)]);

          await expectLater(
            repo(fastest: 600).claim(chainSwap(status: 'claimable')),
            throwsA(isA<SwapsException>()),
          );

          expect(
            stores.where((row) => row.status != SwapStatus.claimable.name),
            isEmpty,
          );
        });

        group('a marked swap with no stored claim, whose signing finds the '
            'lockup spent,', () {
          void stubSigningFindsLockupSpent() {
            stubClaimTxSize();
            when(
              () => boltz.claimLbtcToBtcChainSwap(
                swapId: any(named: 'swapId'),
                claimBitcoinAddress: any(named: 'claimBitcoinAddress'),
                fee: any(named: 'fee'),
                tryCooperate: any(named: 'tryCooperate'),
                acceptZeroConf: any(named: 'acceptZeroConf'),
                counterpartyElectrum: any(named: 'counterpartyElectrum'),
                electrum: any(named: 'electrum'),
              ),
            ).thenThrow(
              BoltzApiException(kind: 'LockupSpent', message: 'spent'),
            );
          }

          void rowIs({required bool marked}) =>
              when(() => storage.fetchUnique(any(), any())).thenAnswer(
                (_) async => (chainModel(status: 'claimable') as ChainSwapModel)
                    .copyWith(preimageSent: marked),
              );

          test(
            'ends when the confirmed spender is not in the wallet',
            () async {
              stubOutspends();
              stubSigningFindsLockupSpent();
              rowIs(marked: true);
              stubSpenders([(txid: 'boltz-refund', confirmed: true)]);

              final result = await repo(fastest: 600)
                  .claim(chainSwap(status: 'claimable'));

              expect(
                (result as Err<String, SwapsFailure>).failure,
                isA<SwapsServerLockupSpentFailure>(),
              );
              expect(stores.last.status, SwapStatus.refundable.name);
            },
          );

          test('is recorded as claimed when the wallet holds the confirmed '
              'spender', () async {
            stubOutspends();
            stubSigningFindsLockupSpent();
            rowIs(marked: true);
            walletTxs['our-unstored-claim'] = const SwapWalletTx(
              txId: 'our-unstored-claim',
              isIncoming: true,
              receivedSat: 0,
            );
            stubSpenders([(txid: 'our-unstored-claim', confirmed: true)]);

            final result = await repo(fastest: 600)
                .claim(chainSwap(status: 'claimable'));

            expect(
              (result as Ok<String, SwapsFailure>).value,
              'our-unstored-claim',
            );
            final recorded = stores.last as ChainSwapModel;
            expect(recorded.status, SwapStatus.completed.name);
            expect(recorded.receiveTxid, 'our-unstored-claim');
          });

          test('is left alone while it is not marked', () async {
            stubOutspends();
            stubSigningFindsLockupSpent();
            rowIs(marked: false);
            stubSpenders([(txid: 'boltz-refund', confirmed: true)]);

            await expectLater(
              repo(fastest: 600).claim(chainSwap(status: 'claimable')),
              throwsA(isA<SwapsException>()),
            );

            expect(
              stores.where((row) => row.status != SwapStatus.claimable.name),
              isEmpty,
            );
          });
        });

        test('an ended chain swap goes straight on to the refund of its own '
            'lockup', () async {
          stubOutspends();
          SwapModel row = chainModel(status: 'claimable', pendingClaim: stored);
          when(() => storage.fetchUnique(any(), any()))
              .thenAnswer((_) async => row);
          when(() => storage.store(any())).thenAnswer((inv) async {
            row = inv.positionalArguments.first as SwapModel;
            stores.add(row);
          });
          stubRefused();
          stubSpenders([(txid: 'boltz-refund', confirmed: true)]);

          await repo(fastest: 600)
              .resolveScriptPath(chainSwap(status: 'claimable'));

          expect(row.status, SwapStatus.refundable.name);
          verify(
            () => boltz.getChainRefundTxSize(
              swapId: any(named: 'swapId'),
              refundAddress: any(named: 'refundAddress'),
              isCooperative: any(named: 'isCooperative'),
              counterpartyElectrum: any(named: 'counterpartyElectrum'),
              electrum: any(named: 'electrum'),
            ),
          ).called(1);
        });
      });

      void stubStoredBroadcastAnswers(String txid) => when(
        () => boltz.broadcastChainSwapClaim(
          swapId: any(named: 'swapId'),
          signedTxHex: any(named: 'signedTxHex'),
          broadcastViaBoltz: any(named: 'broadcastViaBoltz'),
          electrum: any(named: 'electrum'),
        ),
      ).thenAnswer((_) async => txid);

      for (final wording in [
        'Transaction outputs already in utxo set',
        'TRANSACTION ALREADY IN BLOCK CHAIN',
        'txn-already-in-mempool',
        'Txn-Already-Known',
      ]) {
        test('that the node holds ("$wording") and the user\'s own server '
            'shows is recorded', () async {
          lockupChain.known = true;
          storedClaimIs(() => stored);
          stubBroadcastFails(
            'BroadcastRejected',
            'Electrum(Protocol(String("$wording")))',
          );

          final result = await repo(fastest: 600)
              .claim(chainSwap(status: 'claimable'));

          expect((result as Ok<String, SwapsFailure>).value, 'stored-txid');
          expect(countedRefusals(), 0);
        });
      }

      test('paid to an outside address is recorded once its chain knows '
          'it', () async {
        stubOutspends();
        lockupChain.known = true;
        storedClaimIs(() => stored);
        stubBroadcastFails(
          'BroadcastRejected',
          'Electrum(Protocol(String("bad-txns-inputs-missingorspent")))',
        );

        final result = await repo(fastest: 600)
            .claim(chainSwap(status: 'claimable'));

        expect((result as Ok<String, SwapsFailure>).value, 'stored-txid');
        expect(stores.last.status, SwapStatus.completed.name);
        expect(countedRefusals(), 0);
      });

      test('reported as already known but seen nowhere is kept, not '
          'completed and not counted', () async {
        stubOutspends();
        storedClaimIs(() => stored);
        stubBroadcastFails(
          'BroadcastRejected',
          'Electrum(Protocol(String("Transaction outputs already in utxo '
              'set")))',
        );

        await expectLater(
          repo(fastest: 600).claim(chainSwap(status: 'claimable')),
          throwsA(isA<SwapsException>()),
        );

        expect(stores, isEmpty);
        expect(countedRefusals(), 0);
      });

      test('refused but held by the wallet is recorded, not counted', () async {
        stubOutspends();
        walletTxs['stored-txid'] = const SwapWalletTx(
          txId: 'stored-txid',
          isIncoming: true,
          receivedSat: 0,
        );
        storedClaimIs(() => stored);
        stubBroadcastFails(
          'BroadcastRejected',
          'Electrum(Protocol(String("bad-txns-inputs-missingorspent")))',
        );

        final result = await repo(fastest: 600)
            .claim(chainSwap(status: 'claimable'));

        expect((result as Ok<String, SwapsFailure>).value, 'stored-txid');
        expect(stores.last.status, SwapStatus.completed.name);
        expect(countedRefusals(), 0);
        expect((stores.last as ChainSwapModel).pendingClaimTx, isNull);
      });

      test('a server that answers another txid is not believed', () async {
        stubOutspends();
        storedClaimIs(() => stored);
        stubStoredBroadcastAnswers('some-wallet-txid');

        await expectLater(
          repo(fastest: 600).claim(chainSwap(status: 'claimable')),
          throwsA(isA<SwapsException>()),
        );

        expect(
          stores.where((row) => row.status == SwapStatus.completed.name),
          isEmpty,
        );
        expect(countedRefusals(), 0);
      });

      test('refused by one server while another was unreachable is not '
          'counted', () async {
        stubOutspends();
        storedClaimIs(() => stored);
        var calls = 0;
        when(
          () => boltz.broadcastChainSwapClaim(
            swapId: any(named: 'swapId'),
            signedTxHex: any(named: 'signedTxHex'),
            broadcastViaBoltz: any(named: 'broadcastViaBoltz'),
            electrum: any(named: 'electrum'),
          ),
        ).thenAnswer((_) async {
          throw ++calls == 1
              ? BoltzApiException(
                  kind: 'Electrum',
                  message: 'Electrum(IOError(connection refused))',
                )
              : BoltzApiException(
                  kind: 'BroadcastRejected',
                  message:
                      'Electrum(Protocol(String('
                      '"bad-txns-inputs-missingorspent")))',
                );
        });

        await expectLater(
          repo(
            fastest: 600,
            electrumServers: 2,
          ).claim(chainSwap(status: 'claimable')),
          throwsA(isA<SwapsException>()),
        );

        expect(calls, 2);
        expect(countedRefusals(), 0);
      });

      test('refused by every server counts once', () async {
        stubOutspends();
        storedClaimIs(() => stored);
        stubBroadcastFails(
          'BroadcastRejected',
          'Electrum(Protocol(String("min relay fee not met")))',
        );

        await expectLater(
          repo(
            fastest: 600,
            electrumServers: 3,
          ).claim(chainSwap(status: 'claimable')),
          throwsA(isA<SwapsException>()),
        );

        expect(countedRefusals(), 1);
      });

      test('is dropped by the write that records its txid', () async {
        storedClaimIs(() => stored);
        stubStoredBroadcastAnswers('stored-txid');

        await repo(fastest: 600).claim(chainSwap(status: 'claimable'));

        final recorded = stores.whereType<ChainSwapModel>().singleWhere(
          (row) => row.receiveTxid == 'stored-txid',
        );
        expect(recorded.status, SwapStatus.completed.name);
        expect(recorded.pendingClaimTx, isNull);
        expect(recorded.preimageSent, isTrue);
      });

      test('whose record failed after the broadcast is recorded on the '
          'next pass', () async {
        stubOutspends();
        storedClaimIs(() => stored);
        stubStoredBroadcastAnswers('stored-txid');
        when(() => storage.store(any())).thenThrow(StateError('disk full'));

        await expectLater(
          repo(fastest: 600).claim(chainSwap(status: 'claimable')),
          throwsA(anything),
        );

        when(() => storage.store(any())).thenAnswer((inv) async {
          stores.add(inv.positionalArguments.first as SwapModel);
        });
        lockupChain.known = true;
        stubBroadcastFails(
          'BroadcastRejected',
          'Electrum(Protocol(String("Transaction outputs already in utxo '
              'set")))',
        );

        final result = await repo(fastest: 600)
            .claim(chainSwap(status: 'claimable'));

        expect((result as Ok<String, SwapsFailure>).value, 'stored-txid');
        final completed = stores.last as ChainSwapModel;
        expect(completed.receiveTxid, 'stored-txid');
        expect((stores.last as ChainSwapModel).pendingClaimTx, isNull);
      });

      for (final accept in [true, false]) {
        test('a new claim is signed with the user\'s zero-conf choice for '
            'its chain ($accept)', () async {
          stubClaimTxSize();
          when(
            () => boltz.claimLbtcToBtcChainSwap(
              swapId: any(named: 'swapId'),
              claimBitcoinAddress: any(named: 'claimBitcoinAddress'),
              fee: any(named: 'fee'),
              tryCooperate: any(named: 'tryCooperate'),
              acceptZeroConf: any(named: 'acceptZeroConf'),
              counterpartyElectrum: any(named: 'counterpartyElectrum'),
              electrum: any(named: 'electrum'),
            ),
          ).thenAnswer((_) async => stored);
          stubStoredBroadcastAnswers('stored-txid');
          when(() => storage.fetchUnique(any(), any()))
              .thenAnswer((_) async => chainModel(status: 'claimable'));

          await repo(
            fastest: 600,
            zeroConf: ZeroConfPolicy(bitcoin: accept, liquid: !accept),
          ).claim(chainSwap(status: 'claimable'));

          verify(
            () => boltz.claimLbtcToBtcChainSwap(
              swapId: any(named: 'swapId'),
              claimBitcoinAddress: any(named: 'claimBitcoinAddress'),
              fee: any(named: 'fee'),
              tryCooperate: any(named: 'tryCooperate'),
              acceptZeroConf: accept,
              counterpartyElectrum: any(named: 'counterpartyElectrum'),
              electrum: any(named: 'electrum'),
            ),
          ).called(1);
        });
      }

      test('is dropped when the swap records a refund instead', () async {
        storedClaimIs(() => stored);

        await repo().updateSwapFields(
          'D5gdAL9UI29W',
          status: SwapStatus.refunded,
          refundTxid: 'refund-txid',
        );

        final refunded = stores.last as ChainSwapModel;
        expect(refunded.refundTxid, 'refund-txid');
        expect(refunded.pendingClaimTx, isNull);
      });

      test(
        'a co-signed claim whose broadcast fails is not signed again',
        () async {
          stubClaimTxSize();
          stubOutspends();
          PendingClaim? kept;
          storedClaimIs(() => kept);
          when(
            () => boltz.claimLbtcToBtcChainSwap(
              swapId: any(named: 'swapId'),
              claimBitcoinAddress: any(named: 'claimBitcoinAddress'),
              fee: any(named: 'fee'),
              tryCooperate: true,
              acceptZeroConf: any(named: 'acceptZeroConf'),
              counterpartyElectrum: any(named: 'counterpartyElectrum'),
              electrum: any(named: 'electrum'),
            ),
          ).thenAnswer((_) async {
            kept = PendingClaim(
              txHex: 'co-signed-hex',
              txid: 'co-signed-txid',
              feeSat: 900,
              address: 'bc1qclaim',
            );
            return PendingClaim(
              txHex: 'co-signed-hex',
              txid: 'co-signed-txid',
              feeSat: 900,
              address: 'bc1qclaim',
            );
          });
          var broadcasts = 0;
          when(
            () => boltz.broadcastChainSwapClaim(
              swapId: any(named: 'swapId'),
              signedTxHex: 'co-signed-hex',
              broadcastViaBoltz: false,
              electrum: any(named: 'electrum'),
            ),
          ).thenAnswer((_) async {
            if (++broadcasts == 1) throw Exception('broadcast rejected');
            return 'co-signed-txid';
          });

          await expectLater(
            repo(fastest: 600).claim(chainSwap(status: 'claimable')),
            throwsA(isA<SwapsException>()),
          );
          final result = await repo(fastest: 600)
              .claim(chainSwap(status: 'claimable'));

          expect((result as Ok<String, SwapsFailure>).value, 'co-signed-txid');
          expect(broadcasts, 2);
          verify(
            () => boltz.claimLbtcToBtcChainSwap(
              swapId: any(named: 'swapId'),
              claimBitcoinAddress: any(named: 'claimBitcoinAddress'),
              fee: any(named: 'fee'),
              tryCooperate: any(named: 'tryCooperate'),
              acceptZeroConf: any(named: 'acceptZeroConf'),
              counterpartyElectrum: any(named: 'counterpartyElectrum'),
              electrum: any(named: 'electrum'),
            ),
          ).called(1);
        },
      );
    });

    test('a signed claim that never broadcasts leaves the swap open', () async {
      when(
        () => boltz.getChainClaimTxSize(
          swapId: any(named: 'swapId'),
          claimAddress: any(named: 'claimAddress'),
          isCooperative: any(named: 'isCooperative'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenAnswer((_) async => 300);
      when(
        () => boltz.claimLbtcToBtcChainSwap(
          swapId: any(named: 'swapId'),
          claimBitcoinAddress: any(named: 'claimBitcoinAddress'),
          fee: any(named: 'fee'),
          tryCooperate: any(named: 'tryCooperate'),
          acceptZeroConf: any(named: 'acceptZeroConf'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenAnswer(
        (_) async => PendingClaim(
          txHex: 'signed-hex',
          txid: 'claim-txid',
          feeSat: 900,
          address: 'bc1qclaim',
        ),
      );
      when(
        () => boltz.broadcastChainSwapClaim(
          swapId: any(named: 'swapId'),
          signedTxHex: any(named: 'signedTxHex'),
          broadcastViaBoltz: any(named: 'broadcastViaBoltz'),
          electrum: any(named: 'electrum'),
        ),
      ).thenThrow(Exception('broadcast rejected'));
      when(
        () => boltz.checkLockupOutspends(
          swapId: any(named: 'swapId'),
          swapType: any(named: 'swapType'),
          network: any(named: 'network'),
          swapDirection: any(named: 'swapDirection'),
          isClaim: any(named: 'isClaim'),
        ),
      ).thenAnswer((_) async => []);

      await expectLater(
        repo(fastest: 600).claim(chainSwap(status: 'claimable')),
        throwsA(isA<SwapsException>()),
      );

      expect(
        stores.where(
          (stored) =>
              stored.status == SwapStatus.completed.name ||
              (stored is ChainSwapModel && stored.receiveTxid != null),
        ),
        isEmpty,
      );
    });

    test('prices both attempts on the script-path size', () async {
      when(
        () => boltz.getChainClaimTxSize(
          swapId: any(named: 'swapId'),
          claimAddress: any(named: 'claimAddress'),
          isCooperative: true,
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenAnswer((_) async => 200);
      when(
        () => boltz.getChainClaimTxSize(
          swapId: any(named: 'swapId'),
          claimAddress: any(named: 'claimAddress'),
          isCooperative: false,
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenAnswer((_) async => 300);
      when(
        () => boltz.claimLbtcToBtcChainSwap(
          swapId: any(named: 'swapId'),
          claimBitcoinAddress: any(named: 'claimBitcoinAddress'),
          fee: any(named: 'fee'),
          tryCooperate: true,
          acceptZeroConf: any(named: 'acceptZeroConf'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenThrow(Exception('coop refused'));
      when(
        () => boltz.claimLbtcToBtcChainSwap(
          swapId: any(named: 'swapId'),
          claimBitcoinAddress: any(named: 'claimBitcoinAddress'),
          fee: any(named: 'fee'),
          tryCooperate: false,
          acceptZeroConf: any(named: 'acceptZeroConf'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenAnswer((_) async => signedClaim);
      when(
        () => boltz.broadcastChainSwapClaim(
          swapId: any(named: 'swapId'),
          signedTxHex: any(named: 'signedTxHex'),
          broadcastViaBoltz: any(named: 'broadcastViaBoltz'),
          electrum: any(named: 'electrum'),
        ),
      ).thenAnswer((_) async => 'claim-txid');

      await repo(fastest: 600).claim(chainSwap(status: 'claimable'));

      for (final cooperative in [true, false]) {
        verify(
          () => boltz.claimLbtcToBtcChainSwap(
            swapId: any(named: 'swapId'),
            claimBitcoinAddress: any(named: 'claimBitcoinAddress'),
            fee: const frb.TxFee.relative(600 / 300),
            tryCooperate: cooperative,
            acceptZeroConf: any(named: 'acceptZeroConf'),
            counterpartyElectrum: any(named: 'counterpartyElectrum'),
            electrum: any(named: 'electrum'),
          ),
        ).called(1);
      }
      verifyNever(
        () => boltz.getChainClaimTxSize(
          swapId: any(named: 'swapId'),
          claimAddress: any(named: 'claimAddress'),
          isCooperative: true,
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      );
    });

    test('a reached lockup timeout is not reported as an outage', () async {
      when(
        () => boltz.getChainClaimTxSize(
          swapId: any(named: 'swapId'),
          claimAddress: any(named: 'claimAddress'),
          isCooperative: any(named: 'isCooperative'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenAnswer((_) async => 200);
      when(
        () => boltz.checkLockupOutspends(
          swapId: any(named: 'swapId'),
          swapType: any(named: 'swapType'),
          network: any(named: 'network'),
          swapDirection: any(named: 'swapDirection'),
          isClaim: any(named: 'isClaim'),
        ),
      ).thenAnswer((_) async => []);
      when(
        () => boltz.claimLbtcToBtcChainSwap(
          swapId: any(named: 'swapId'),
          claimBitcoinAddress: any(named: 'claimBitcoinAddress'),
          fee: any(named: 'fee'),
          tryCooperate: any(named: 'tryCooperate'),
          acceptZeroConf: any(named: 'acceptZeroConf'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenThrow(
        BoltzApiException(
          kind: 'LockupTimeoutReached',
          message: 'Lockup timeout has been reached',
        ),
      );

      final result = await repo(fastest: 1)
          .claim(chainSwap(status: 'claimable'));

      expect(
        result,
        isA<Err<String, SwapsFailure>>().having(
          (result) => result.failure,
          'failure',
          isA<SwapsUnexpectedFailure>(),
        ),
      );
    });

    test('an underfunded lockup is an invalid lockup, not an outage', () async {
      when(
        () => boltz.getChainClaimTxSize(
          swapId: any(named: 'swapId'),
          claimAddress: any(named: 'claimAddress'),
          isCooperative: any(named: 'isCooperative'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenAnswer((_) async => 200);
      when(
        () => boltz.checkLockupOutspends(
          swapId: any(named: 'swapId'),
          swapType: any(named: 'swapType'),
          network: any(named: 'network'),
          swapDirection: any(named: 'swapDirection'),
          isClaim: any(named: 'isClaim'),
        ),
      ).thenAnswer((_) async => []);
      when(
        () => boltz.claimLbtcToBtcChainSwap(
          swapId: any(named: 'swapId'),
          claimBitcoinAddress: any(named: 'claimBitcoinAddress'),
          fee: any(named: 'fee'),
          tryCooperate: any(named: 'tryCooperate'),
          acceptZeroConf: any(named: 'acceptZeroConf'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenThrow(
        BoltzApiException(
          kind: 'LockupUnderfunded',
          message: 'Lockup is underfunded',
        ),
      );

      final result = await repo(fastest: 1)
          .claim(chainSwap(status: 'claimable'));

      expect(
        result,
        isA<Err<String, SwapsFailure>>().having(
          (result) => result.failure,
          'failure',
          isA<SwapsInvalidLockupFailure>().having(
            (failure) => failure.issue,
            'issue',
            SwapLockupIssue.amountMismatch,
          ),
        ),
      );
    });

    for (final kind in ['LockupNotVisible', 'LockupNotConfirmed']) {
      void stubClaimSetup() {
        when(
          () => boltz.getChainClaimTxSize(
            swapId: any(named: 'swapId'),
            claimAddress: any(named: 'claimAddress'),
            isCooperative: any(named: 'isCooperative'),
            counterpartyElectrum: any(named: 'counterpartyElectrum'),
            electrum: any(named: 'electrum'),
          ),
        ).thenAnswer((_) async => 200);
        when(
          () => boltz.checkLockupOutspends(
            swapId: any(named: 'swapId'),
            swapType: any(named: 'swapType'),
            network: any(named: 'network'),
            swapDirection: any(named: 'swapDirection'),
            isClaim: any(named: 'isClaim'),
          ),
        ).thenAnswer((_) async => []);
      }

      test('a lockup the user\'s server does not list yet signs nothing and '
          'is tried again ($kind)', () async {
        stubClaimSetup();
        when(
          () => boltz.claimLbtcToBtcChainSwap(
            swapId: any(named: 'swapId'),
            claimBitcoinAddress: any(named: 'claimBitcoinAddress'),
            fee: any(named: 'fee'),
            tryCooperate: any(named: 'tryCooperate'),
            acceptZeroConf: any(named: 'acceptZeroConf'),
            counterpartyElectrum: any(named: 'counterpartyElectrum'),
            electrum: any(named: 'electrum'),
          ),
        ).thenThrow(BoltzApiException(kind: kind, message: kind));

        final result = await repo(fastest: 1)
            .claim(chainSwap(status: 'claimable'));

        expect(
          (result as Err<String, SwapsFailure>).failure,
          isA<SwapsLockupNotVisibleFailure>(),
        );
        verifyNever(
          () => boltz.claimLbtcToBtcChainSwap(
            swapId: any(named: 'swapId'),
            claimBitcoinAddress: any(named: 'claimBitcoinAddress'),
            fee: any(named: 'fee'),
            tryCooperate: false,
            acceptZeroConf: any(named: 'acceptZeroConf'),
            counterpartyElectrum: any(named: 'counterpartyElectrum'),
            electrum: any(named: 'electrum'),
          ),
        );
      });

      test('a cooperative reply claiming no lockup cannot stop the script-path '
          'claim ($kind)', () async {
        stubClaimSetup();
        when(
          () => boltz.claimLbtcToBtcChainSwap(
            swapId: any(named: 'swapId'),
            claimBitcoinAddress: any(named: 'claimBitcoinAddress'),
            fee: any(named: 'fee'),
            tryCooperate: true,
            acceptZeroConf: any(named: 'acceptZeroConf'),
            counterpartyElectrum: any(named: 'counterpartyElectrum'),
            electrum: any(named: 'electrum'),
          ),
        ).thenThrow(
          BoltzApiException(
            kind: preimageSentKind,
            causeKind: 'HTTPStatusNotSuccess',
            statusCode: 400,
            message: 'HTTP Status Not Success: 400, $kind',
          ),
        );
        when(
          () => boltz.claimLbtcToBtcChainSwap(
            swapId: any(named: 'swapId'),
            claimBitcoinAddress: any(named: 'claimBitcoinAddress'),
            fee: any(named: 'fee'),
            tryCooperate: false,
            acceptZeroConf: any(named: 'acceptZeroConf'),
            counterpartyElectrum: any(named: 'counterpartyElectrum'),
            electrum: any(named: 'electrum'),
          ),
        ).thenAnswer((_) async => signedClaim);
        when(
          () => boltz.broadcastChainSwapClaim(
            swapId: any(named: 'swapId'),
            signedTxHex: any(named: 'signedTxHex'),
            broadcastViaBoltz: any(named: 'broadcastViaBoltz'),
            electrum: any(named: 'electrum'),
          ),
        ).thenAnswer((_) async => 'claim-txid');

        final result = await repo(fastest: 1)
            .claim(chainSwap(status: 'claimable'));

        expect(
          result,
          isA<Ok<String, SwapsFailure>>().having(
            (result) => result.value,
            'txid',
            'claim-txid',
          ),
        );
      });
    }

    test(
      'signs nothing while the claim cannot be priced at a live rate',
      () async {
        when(
          () => boltz.getChainClaimTxSize(
            swapId: any(named: 'swapId'),
            claimAddress: any(named: 'claimAddress'),
            isCooperative: any(named: 'isCooperative'),
            counterpartyElectrum: any(named: 'counterpartyElectrum'),
            electrum: any(named: 'electrum'),
          ),
        ).thenThrow(Exception('sizing failed'));
        stubClaimBroadcast();

        await expectLater(
          repo(fastest: 900)
              .claim(chainSwap(status: 'claimable', claimFees: 300)),
          throwsA(isA<SwapsException>()),
        );

        verifyNever(
          () => boltz.claimLbtcToBtcChainSwap(
            swapId: any(named: 'swapId'),
            claimBitcoinAddress: any(named: 'claimBitcoinAddress'),
            fee: any(named: 'fee'),
            tryCooperate: any(named: 'tryCooperate'),
            acceptZeroConf: any(named: 'acceptZeroConf'),
            counterpartyElectrum: any(named: 'counterpartyElectrum'),
            electrum: any(named: 'electrum'),
          ),
        );
      },
    );

    test('sizes a chain claim against the user\'s electrum', () async {
      when(
        () => boltz.getChainClaimTxSize(
          swapId: any(named: 'swapId'),
          claimAddress: any(named: 'claimAddress'),
          isCooperative: any(named: 'isCooperative'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenAnswer((_) async => 200);
      when(
        () => boltz.claimLbtcToBtcChainSwap(
          swapId: any(named: 'swapId'),
          claimBitcoinAddress: any(named: 'claimBitcoinAddress'),
          fee: any(named: 'fee'),
          tryCooperate: any(named: 'tryCooperate'),
          acceptZeroConf: any(named: 'acceptZeroConf'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenThrow(Exception('broadcast failed'));

      await expectLater(
        repo().claim(
          chainSwap(status: 'claimable', sendTxid: 'lockup-txid'),
          scriptPathOnly: true,
        ),
        throwsA(isA<SwapsException>()),
      );
      verify(
        () => boltz.getChainClaimTxSize(
          swapId: any(named: 'swapId'),
          claimAddress: any(named: 'claimAddress'),
          isCooperative: any(named: 'isCooperative'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: _PassthroughElectrum.connection,
        ),
      ).called(1);
    });
  });

  group('a lockup the provider reports only as unconfirmed', () {
    late SwapModel row;

    setUp(() {
      row = (chainModel(status: 'paid') as ChainSwapModel).copyWith(
        creationTime: DateTime.now().millisecondsSinceEpoch,
      );
      when(() => storage.store(any())).thenAnswer((invocation) async {
        row = invocation.positionalArguments.first as SwapModel;
        stores.add(row);
      });
      when(() => storage.fetchUnique(any(), any()))
          .thenAnswer((_) async => row);
      when(
        () => boltz.getChainClaimTxSize(
          swapId: any(named: 'swapId'),
          claimAddress: any(named: 'claimAddress'),
          isCooperative: any(named: 'isCooperative'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenAnswer((_) async => 200);
      when(
        () => boltz.broadcastChainSwapClaim(
          swapId: any(named: 'swapId'),
          signedTxHex: any(named: 'signedTxHex'),
          broadcastViaBoltz: any(named: 'broadcastViaBoltz'),
          electrum: any(named: 'electrum'),
        ),
      ).thenAnswer((_) async => 'claim-txid');
    });

    Future<Object?> signing() => boltz.claimLbtcToBtcChainSwap(
      swapId: any(named: 'swapId'),
      claimBitcoinAddress: any(named: 'claimBitcoinAddress'),
      fee: any(named: 'fee'),
      tryCooperate: any(named: 'tryCooperate'),
      acceptZeroConf: any(named: 'acceptZeroConf'),
      counterpartyElectrum: any(named: 'counterpartyElectrum'),
      electrum: any(named: 'electrum'),
    );

    test('is claimed once the user\'s server holds it confirmed', () async {
      when(signing).thenAnswer(
        (_) async => PendingClaim(
          txHex: 'claim-hex',
          txid: 'claim-txid',
          feeSat: 900,
          address: 'bc1qclaim',
        ),
      );

      final result = await repo().resolve(row.toEntity());

      expect(result, isA<Ok<Swap, SwapsFailure>>());
      final claimed = row as ChainSwapModel;
      expect(claimed.receiveTxid, 'claim-txid');
      expect(claimed.status, SwapStatus.completed.name);
    });

    for (final (what, kind, failsAt) in [
      ('not confirmed there yet', 'LockupNotConfirmed', 'signing'),
      ('not on the user\'s server yet', 'LockupNotVisible', 'sizing'),
    ]) {
      test('waits quietly while it is $what', () async {
        final error = BoltzApiException(kind: kind, message: kind);
        if (failsAt == 'sizing') {
          when(
            () => boltz.getChainClaimTxSize(
              swapId: any(named: 'swapId'),
              claimAddress: any(named: 'claimAddress'),
              isCooperative: any(named: 'isCooperative'),
              counterpartyElectrum: any(named: 'counterpartyElectrum'),
              electrum: any(named: 'electrum'),
            ),
          ).thenThrow(error);
        } else {
          when(signing).thenThrow(error);
        }

        final result = await repo().resolve(row.toEntity());

        expect(result, isA<Ok<Swap, SwapsFailure>>());
        final waiting = row as ChainSwapModel;
        expect(waiting.receiveTxid, isNull);
        expect(waiting.status, SwapStatus.paid.name);
        expect(waiting.preimageSent, isFalse);
        if (failsAt == 'sizing') verifyNever(signing);
      });
    }

    Future<Object?> refunding() => boltz.refundLbtcToBtcChainSwap(
      swapId: any(named: 'swapId'),
      refundLiquidAddress: any(named: 'refundLiquidAddress'),
      absoluteFees: any(named: 'absoluteFees'),
      tryCooperate: any(named: 'tryCooperate'),
      counterpartyElectrum: any(named: 'counterpartyElectrum'),
      electrum: any(named: 'electrum'),
    );

    test('a day on, a lockup the user\'s server holds is still claimed, '
        'never refunded', () async {
      row = chainModel(status: 'paid');
      when(signing).thenAnswer(
        (_) async => PendingClaim(
          txHex: 'claim-hex',
          txid: 'claim-txid',
          feeSat: 900,
          address: 'bc1qclaim',
        ),
      );

      await repo().resolve(row.toEntity());

      expect((row as ChainSwapModel).receiveTxid, 'claim-txid');
      verifyNever(refunding);
    });

    test('a day on with no provider lockup at all, our lockup is refunded '
        'once the chain allows it', () async {
      row = chainModel(status: 'paid');
      when(
        () => boltz.getChainClaimTxSize(
          swapId: any(named: 'swapId'),
          claimAddress: any(named: 'claimAddress'),
          isCooperative: any(named: 'isCooperative'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenThrow(BoltzApiException(kind: 'LockupNotVisible', message: 'none'));
      when(refunding)
          .thenThrow(BoltzApiException(kind: 'Timelock', message: 'non-final'));

      await repo().resolve(row.toEntity());

      verifyNever(signing);
      verify(refunding).called(1);
    });
  });

  group('refund', () {
    test(
      'an unavailable destination never persists or broadcasts a refund',
      () async {
        when(() => storage.fetchUnique(any(), any()))
            .thenAnswer((_) async => chainModel(refundAddress: null));
        const failure = SwapsUnexpectedFailure('Receive address unavailable');
        final requested = <String>[];
        final repository = repo(
          newAddressFor: (walletId) async {
            requested.add(walletId);
            return const Err(failure);
          },
        );

        final result = await repository.resolveScriptPath(
          chainSwap(refundAddress: null),
        );

        expect(
          result,
          isA<Err<Swap, SwapsFailure>>().having(
            (result) => result.failure,
            'failure',
            same(failure),
          ),
        );
        expect(requested, ['w-liquid']);
        verifyNever(() => storage.store(any()));
        verifyNever(
          () => boltz.getChainRefundTxSize(
            swapId: any(named: 'swapId'),
            refundAddress: any(named: 'refundAddress'),
            isCooperative: any(named: 'isCooperative'),
            counterpartyElectrum: any(named: 'counterpartyElectrum'),
            electrum: any(named: 'electrum'),
          ),
        );
      },
    );

    test('broadcasts and settles with fee floored and capped', () async {
      when(
        () => boltz.refundLbtcToBtcChainSwap(
          swapId: any(named: 'swapId'),
          refundLiquidAddress: any(named: 'refundLiquidAddress'),
          absoluteFees: any(named: 'absoluteFees'),
          tryCooperate: any(named: 'tryCooperate'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenAnswer((_) async => 'signed-hex');
      when(
        () => boltz.broadcastChainSwapRefund(
          swapId: any(named: 'swapId'),
          signedTxHex: any(named: 'signedTxHex'),
          broadcastViaBoltz: any(named: 'broadcastViaBoltz'),
          electrum: any(named: 'electrum'),
        ),
      ).thenAnswer((_) async => 'refund-txid');

      final txid = await repo().refund(chainSwap());

      expect(
        txid,
        isA<Ok<String, SwapsFailure>>().having(
          (result) => result.value,
          'txid',
          'refund-txid',
        ),
      );
      final stored =
          verify(() => storage.store(captureAny())).captured.last as SwapModel;
      expect(stored.status, SwapStatus.refunded.name);
    });

    test('refund logs omit swap id, txid, and foreign error details on coop fallback', () async {
      final previousLogger = log;
      final previousSwapsLog = swapsLog;
      final recorder = _RecordingLogger();
      log = recorder;
      swapsLog = const BullSwapsLog();
      addTearDown(() {
        swapsLog = previousSwapsLog;
        log = previousLogger;
      });

      const canaryTxid = 'canary-refund-txid-9999';
      const canaryForeignError = 'canary-foreign-coop-error';
      when(
        () => boltz.refundLbtcToBtcChainSwap(
          swapId: any(named: 'swapId'),
          refundLiquidAddress: any(named: 'refundLiquidAddress'),
          absoluteFees: any(named: 'absoluteFees'),
          tryCooperate: true,
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenThrow(StateError(canaryForeignError));
      when(
        () => boltz.refundLbtcToBtcChainSwap(
          swapId: any(named: 'swapId'),
          refundLiquidAddress: any(named: 'refundLiquidAddress'),
          absoluteFees: any(named: 'absoluteFees'),
          tryCooperate: false,
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenAnswer((_) async => 'signed-hex');
      when(
        () => boltz.broadcastChainSwapRefund(
          swapId: any(named: 'swapId'),
          signedTxHex: any(named: 'signedTxHex'),
          broadcastViaBoltz: any(named: 'broadcastViaBoltz'),
          electrum: any(named: 'electrum'),
        ),
      ).thenAnswer((_) async => canaryTxid);

      final swap = chainSwap();
      final result = await repo().refund(swap);
      expect(
        result,
        isA<Ok<String, SwapsFailure>>().having(
          (ok) => ok.value,
          'txid',
          canaryTxid,
        ),
      );
      final stored =
          verify(() => storage.store(captureAny())).captured.last as SwapModel;
      expect(stored.status, SwapStatus.refunded.name);

      final combined = [
        ...recorder.messages,
        ...recorder.errors.map((e) => '$e'),
        ...recorder.traces.map((t) => '$t'),
      ].join('\n');
      expect(combined, isNot(contains(swap.id)));
      expect(combined, isNot(contains(canaryTxid)));
      expect(combined, isNot(contains(canaryForeignError)));
      expect(combined, contains('SWAPS: coop refund failed'));
      expect(combined, contains('SWAPS: refund succeeded'));
      expect(combined, isNot(contains('lq1refund')));
      expect(combined, isNot(contains('lockup-txid')));
    });

    test('does NOT settle on an in-wallet but outgoing spend of the lockup '
        '(change consolidation)', () async {
      when(
        () => boltz.refundLbtcToBtcChainSwap(
          swapId: any(named: 'swapId'),
          refundLiquidAddress: any(named: 'refundLiquidAddress'),
          absoluteFees: any(named: 'absoluteFees'),
          tryCooperate: any(named: 'tryCooperate'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenThrow(Exception('broadcast failed'));
      when(
        () => boltz.checkLockupOutspends(
          swapId: any(named: 'swapId'),
          swapType: any(named: 'swapType'),
          network: any(named: 'network'),
          swapDirection: any(named: 'swapDirection'),
          isClaim: any(named: 'isClaim'),
        ),
      ).thenAnswer(
        (_) async => const [SwapTxOutspendModel(txid: 'change-spend')],
      );
      walletTxs['change-spend'] = const SwapWalletTx(
        txId: 'change-spend',
        isIncoming: false,
        receivedSat: 0,
      );

      await expectLater(
        repo().refund(chainSwap()),
        throwsA(isA<SwapsException>()),
      );
      verifyNever(() => storage.store(any()));
    });

    test('non-final failure skips the outspend recovery entirely', () async {
      when(
        () => boltz.refundLbtcToBtcChainSwap(
          swapId: any(named: 'swapId'),
          refundLiquidAddress: any(named: 'refundLiquidAddress'),
          absoluteFees: any(named: 'absoluteFees'),
          tryCooperate: any(named: 'tryCooperate'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenThrow(Exception('non-BIP68-final'));

      await expectLater(
        repo().refund(chainSwap()),
        throwsA(isA<SwapsException>()),
      );
      verifyNever(
        () => boltz.checkLockupOutspends(
          swapId: any(named: 'swapId'),
          swapType: any(named: 'swapType'),
          network: any(named: 'network'),
          swapDirection: any(named: 'swapDirection'),
          isClaim: any(named: 'isClaim'),
        ),
      );
    });

    test('custom electrum never asks a third-party explorer', () async {
      when(
        () => boltz.refundLbtcToBtcChainSwap(
          swapId: any(named: 'swapId'),
          refundLiquidAddress: any(named: 'refundLiquidAddress'),
          absoluteFees: any(named: 'absoluteFees'),
          tryCooperate: any(named: 'tryCooperate'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenThrow(Exception('broadcast failed'));

      await expectLater(
        repo(customElectrum: true).refund(chainSwap()),
        throwsA(isA<SwapsException>()),
      );
      verifyNever(
        () => boltz.checkLockupOutspends(
          swapId: any(named: 'swapId'),
          swapType: any(named: 'swapType'),
          network: any(named: 'network'),
          swapDirection: any(named: 'swapDirection'),
          isClaim: any(named: 'isClaim'),
        ),
      );
    });

    test('is idempotent on a recorded refund txid', () async {
      when(() => storage.fetchUnique(any(), any()))
          .thenAnswer((_) async => chainModel(refundTxid: 'already-done'));

      final txid = await repo().refund(chainSwap(refundTxid: 'already-done'));

      expect(
        txid,
        isA<Ok<String, SwapsFailure>>().having(
          (result) => result.value,
          'txid',
          'already-done',
        ),
      );
      verifyNever(() => storage.store(any()));
    });

    test('a stale copy of the swap never refunds a recorded refund', () async {
      when(() => storage.fetchUnique(any(), any()))
          .thenAnswer((_) async => chainModel(refundTxid: 'already-done'));

      final txid = await repo().refund(chainSwap());

      expect(
        txid,
        isA<Ok<String, SwapsFailure>>().having(
          (result) => result.value,
          'txid',
          'already-done',
        ),
      );
      verifyNever(() => storage.store(any()));
    });
  });

  group('resolveScriptPath (zero Boltz)', () {
    test('a claimable swap whose claim keeps failing a day later is never '
        'given up for a refund', () async {
      when(() => storage.fetchUnique(any(), any())).thenAnswer(
        (_) async =>
            stores.isEmpty ? chainModel(status: 'claimable') : stores.last,
      );
      when(
        () => boltz.getChainClaimTxSize(
          swapId: any(named: 'swapId'),
          claimAddress: any(named: 'claimAddress'),
          isCooperative: any(named: 'isCooperative'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenAnswer((_) async => 200);
      when(
        () => boltz.claimLbtcToBtcChainSwap(
          swapId: any(named: 'swapId'),
          claimBitcoinAddress: any(named: 'claimBitcoinAddress'),
          fee: any(named: 'fee'),
          tryCooperate: any(named: 'tryCooperate'),
          acceptZeroConf: any(named: 'acceptZeroConf'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenThrow(Exception('No Bitcoin UTXO detected for this script'));
      when(
        () => boltz.checkLockupOutspends(
          swapId: any(named: 'swapId'),
          swapType: any(named: 'swapType'),
          network: any(named: 'network'),
          swapDirection: any(named: 'swapDirection'),
          isClaim: any(named: 'isClaim'),
        ),
      ).thenAnswer((_) async => []);
      when(
        () => boltz.refundLbtcToBtcChainSwap(
          swapId: any(named: 'swapId'),
          refundLiquidAddress: any(named: 'refundLiquidAddress'),
          absoluteFees: any(named: 'absoluteFees'),
          tryCooperate: any(named: 'tryCooperate'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenAnswer((_) async => 'signed-hex');
      when(
        () => boltz.broadcastChainSwapRefund(
          swapId: any(named: 'swapId'),
          signedTxHex: any(named: 'signedTxHex'),
          broadcastViaBoltz: any(named: 'broadcastViaBoltz'),
          electrum: any(named: 'electrum'),
        ),
      ).thenAnswer((_) async => 'refund-txid');

      final result = await repo().resolve(
        chainModel(status: 'claimable').toEntity(),
      );

      expect(result, isA<Err<Swap, SwapsFailure>>());
      verifyNever(
        () => boltz.refundLbtcToBtcChainSwap(
          swapId: any(named: 'swapId'),
          refundLiquidAddress: any(named: 'refundLiquidAddress'),
          absoluteFees: any(named: 'absoluteFees'),
          tryCooperate: any(named: 'tryCooperate'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      );
    });

    test('refunds a stuck swap script-path only — never requests a Boltz '
        'cooperative signature and broadcasts via electrum', () async {
      when(
        () => boltz.refundLbtcToBtcChainSwap(
          swapId: any(named: 'swapId'),
          refundLiquidAddress: any(named: 'refundLiquidAddress'),
          absoluteFees: any(named: 'absoluteFees'),
          tryCooperate: any(named: 'tryCooperate'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenAnswer((_) async => 'signed-hex');
      when(
        () => boltz.broadcastChainSwapRefund(
          swapId: any(named: 'swapId'),
          signedTxHex: any(named: 'signedTxHex'),
          broadcastViaBoltz: any(named: 'broadcastViaBoltz'),
          electrum: any(named: 'electrum'),
        ),
      ).thenAnswer((_) async => 'refund-txid');

      final result = await repo().resolveScriptPath(chainSwap());

      expect(result, isA<Ok<Swap, SwapsFailure>>());
      expect(
        stores.last.toEntity(),
        isA<ChainSwap>().having(
          (s) => s.refundTxid,
          'refundTxid',
          'refund-txid',
        ),
      );
      final tryCooperate = verify(
        () => boltz.refundLbtcToBtcChainSwap(
          swapId: any(named: 'swapId'),
          refundLiquidAddress: any(named: 'refundLiquidAddress'),
          absoluteFees: any(named: 'absoluteFees'),
          tryCooperate: captureAny(named: 'tryCooperate'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).captured;
      expect(
        tryCooperate,
        everyElement(isFalse),
        reason: 'cooperative signing would call the Boltz API',
      );
      final broadcastViaBoltz = verify(
        () => boltz.broadcastChainSwapRefund(
          swapId: any(named: 'swapId'),
          signedTxHex: any(named: 'signedTxHex'),
          broadcastViaBoltz: captureAny(named: 'broadcastViaBoltz'),
          electrum: any(named: 'electrum'),
        ),
      ).captured;
      expect(broadcastViaBoltz, everyElement(isFalse));
    });

    test('a failed script-path resolve does NOT fall back to the Boltz '
        'outspend lookup', () async {
      when(
        () => boltz.refundLbtcToBtcChainSwap(
          swapId: any(named: 'swapId'),
          refundLiquidAddress: any(named: 'refundLiquidAddress'),
          absoluteFees: any(named: 'absoluteFees'),
          tryCooperate: any(named: 'tryCooperate'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenThrow(Exception('broadcast failed'));

      final result = await repo().resolveScriptPath(chainSwap());

      expect(result, isA<Err<Swap, SwapsFailure>>());
      verifyNever(
        () => boltz.checkLockupOutspends(
          swapId: any(named: 'swapId'),
          swapType: any(named: 'swapType'),
          network: any(named: 'network'),
          swapDirection: any(named: 'swapDirection'),
          isClaim: any(named: 'isClaim'),
        ),
      );
    });
  });

  group('verifyCompletions', () {
    test(
      'cache-first: a claim found in the cache causes no sync and no write',
      () async {
        var syncRequested = false;
        final r = BoltzSwapRepository(
          boltz: boltz,
          environment: NetworkEnv.mainnet,
          electrum: _PassthroughElectrum(),
          lockupChain: lockupChain,
          newAddressFor: (w) async => Ok('a'),
          walletTx: (t, {required walletId}) async => null,
          walletTxs: (walletId, {bool sync = false}) async {
            if (sync) syncRequested = true;
            return const [
              SwapWalletTx(
                txId: 'claim-txid',
                isIncoming: true,
                receivedSat: 0,
              ),
            ];
          },
          fastestFee: ({
            required int txSize,
            required bool isLiquid,
            required NetworkEnv environment,
          }) async => 50,
          wallets: ({required NetworkEnv environment}) async => const [],
          zeroConf: () async => const ZeroConfPolicy(),
          swapMasterKeySource: ({required NetworkEnv environment}) async =>
              null,
        );
        when(
          () => storage.fetchAll(
            walletId: any(named: 'walletId'),
            networks: any(named: 'networks'),
          ),
        ).thenAnswer(
          (_) async => [
            chainModel(status: 'completed', receiveTxid: 'claim-txid'),
          ],
        );

        await r.verifyCompletions();

        expect(syncRequested, isFalse);
        verifyNever(() => storage.store(any()));
      },
    );

    test(
      'retracts and reopens when the claim is missing even after a sync',
      () async {
        when(
          () => storage.fetchAll(
            walletId: any(named: 'walletId'),
            networks: any(named: 'networks'),
          ),
        ).thenAnswer(
          (_) async => [
            chainModel(status: 'completed', receiveTxid: 'bogus-claim'),
          ],
        );
        when(() => storage.fetchUnique(any(), any())).thenAnswer(
          (_) async => chainModel(status: 'completed', receiveTxid: 'bogus'),
        );
        walletTxs['some-other-tx'] = const SwapWalletTx(
          txId: 'some-other-tx',
          isIncoming: true,
          receivedSat: 0,
        );

        await repo().verifyCompletions();

        final stored =
            verify(() => storage.store(captureAny())).captured.last
                as SwapModel;
        expect(stored.status, SwapStatus.claimable.name);
        expect(stored.toEntity().nextAction, SwapAction.claim);
      },
    );

    test(
      'keeps the recorded claim when wallet history cannot refresh',
      () async {
        when(
          () => storage.fetchAll(
            walletId: any(named: 'walletId'),
            networks: any(named: 'networks'),
          ),
        ).thenAnswer(
          (_) async => [
            chainModel(status: 'completed', receiveTxid: 'claim-txid'),
          ],
        );
        walletTxs['unrelated'] = const SwapWalletTx(
          txId: 'unrelated',
          isIncoming: true,
          receivedSat: 0,
        );
        refreshedHistoryUnavailable = true;

        await repo().verifyCompletions();

        verifyNever(() => storage.store(any()));
      },
    );

    test('reopens completed rows with funds locked and no txids', () async {
      when(
        () => storage.fetchAll(
          walletId: any(named: 'walletId'),
          networks: any(named: 'networks'),
        ),
      ).thenAnswer((_) async => [chainModel(status: 'completed')]);
      when(() => storage.fetchUnique(any(), any()))
          .thenAnswer((_) async => chainModel(status: 'completed'));

      await repo().verifyCompletions();

      final stored =
          verify(() => storage.store(captureAny())).captured.last as SwapModel;
      expect(stored.status, SwapStatus.claimable.name);
      expect(stored.toEntity().nextAction, SwapAction.claim);
    });

    test('retracts a reverse completion whose claim vanished — reopens '
        'claimable with the pinned claim fee cleared', () async {
      final reverse = SwapModel.lnReceive(
        id: 'reverse-1',
        type: SwapType.lightningToBitcoin.name,
        status: 'completed',
        network: swapNetworkForType(
          SwapType.lightningToBitcoin,
          NetworkEnv.mainnet,
        ).persistenceCode,
        keyIndex: 1,
        creationTime: DateTime(2026, 7).millisecondsSinceEpoch,
        receiveWalletId: 'w-btc',
        invoice: 'lnbc1',
        receiveTxid: 'evicted-claim',
        claimFees: 3000,
      );
      when(
        () => storage.fetchAll(
          walletId: any(named: 'walletId'),
          networks: any(named: 'networks'),
        ),
      ).thenAnswer((_) async => [reverse]);
      when(() => storage.fetchUnique(any(), any()))
          .thenAnswer((_) async => reverse);
      walletTxs['unrelated'] = const SwapWalletTx(
        txId: 'unrelated',
        isIncoming: true,
        receivedSat: 0,
      );

      await repo().verifyCompletions();

      final stored =
          verify(() => storage.store(captureAny())).captured.last as SwapModel;
      expect(stored.status, SwapStatus.claimable.name);
      expect((stored as LnReceiveSwapModel).receiveTxid, isNull);
      expect(stored.claimFees, 0);
    });

    test('never touches an MRH direct payment', () async {
      final direct = SwapModel.lnReceive(
        id: 'mrh-1',
        type: SwapType.lightningToLiquid.name,
        status: 'completed',
        network: swapNetworkForType(
          SwapType.lightningToLiquid,
          NetworkEnv.mainnet,
        ).persistenceCode,
        keyIndex: 2,
        creationTime: DateTime(2026, 7).millisecondsSinceEpoch,
        receiveWalletId: 'w-liquid',
        invoice: 'lnbc1',
        receiveTxid: 'direct-payment',
        wasDirectPayment: true,
      );
      when(
        () => storage.fetchAll(
          walletId: any(named: 'walletId'),
          networks: any(named: 'networks'),
        ),
      ).thenAnswer((_) async => [direct]);

      await repo().verifyCompletions();

      verifyNever(() => storage.store(any()));
    });
  });

  group('outspend recovery evidence binding', () {
    void stubFailedRefund() {
      when(
        () => boltz.refundLbtcToBtcChainSwap(
          swapId: any(named: 'swapId'),
          refundLiquidAddress: any(named: 'refundLiquidAddress'),
          absoluteFees: any(named: 'absoluteFees'),
          tryCooperate: any(named: 'tryCooperate'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenThrow(Exception('broadcast failed'));
    }

    void stubOutspends(String spenderTxid) {
      when(
        () => boltz.checkLockupOutspends(
          swapId: any(named: 'swapId'),
          swapType: any(named: 'swapType'),
          network: any(named: 'network'),
          swapDirection: any(named: 'swapDirection'),
          isClaim: any(named: 'isClaim'),
        ),
      ).thenAnswer((_) async => [SwapTxOutspendModel(txid: spenderTxid)]);
    }

    test('rejects an incoming candidate already recorded on another swap '
        '(hostile-backend replay)', () async {
      stubFailedRefund();
      stubOutspends('historical-claim');
      walletTxs['historical-claim'] = const SwapWalletTx(
        txId: 'historical-claim',
        isIncoming: true,
        receivedSat: 0,
        spendsTxIds: ['lockup-txid'],
      );
      when(
        () => storage.fetchAll(
          walletId: any(named: 'walletId'),
          networks: any(named: 'networks'),
        ),
      ).thenAnswer(
        (_) async => [
          SwapModel.chain(
            id: 'other-swap',
            type: SwapType.liquidToBitcoin.name,
            status: 'completed',
            network: swapNetworkForType(
              SwapType.liquidToBitcoin,
              NetworkEnv.mainnet,
            ).persistenceCode,
            keyIndex: 9,
            creationTime: DateTime(2026, 5).millisecondsSinceEpoch,
            sendWalletId: 'w-liquid',
            paymentAddress: 'lq1old',
            paymentAmount: 50000,
            receiveTxid: 'historical-claim',
          ),
        ],
      );

      await expectLater(
        repo().refund(chainSwap()),
        throwsA(isA<SwapsException>()),
      );
      verifyNever(() => storage.store(any()));
    });

    test(
      'rejects an incoming candidate that does not spend our lockup',
      () async {
        stubFailedRefund();
        stubOutspends('foreign-incoming');
        walletTxs['foreign-incoming'] = const SwapWalletTx(
          txId: 'foreign-incoming',
          isIncoming: true,
          receivedSat: 0,
          spendsTxIds: ['someone-elses-tx'],
        );

        await expectLater(
          repo().refund(chainSwap()),
          throwsA(isA<SwapsException>()),
        );
        verifyNever(() => storage.store(any()));
      },
    );

    test(
      'settles on an incoming candidate that DOES spend our lockup',
      () async {
        stubFailedRefund();
        stubOutspends('true-refund');
        walletTxs['true-refund'] = const SwapWalletTx(
          txId: 'true-refund',
          isIncoming: true,
          receivedSat: 0,
          spendsTxIds: ['lockup-txid'],
        );

        final txid = await repo().refund(chainSwap());

        expect(
          txid,
          isA<Ok<String, SwapsFailure>>().having(
            (result) => result.value,
            'txid',
            'true-refund',
          ),
        );
        final stored =
            verify(() => storage.store(captureAny())).captured.last
                as SwapModel;
        expect(stored.status, SwapStatus.refunded.name);
        expect((stored as ChainSwapModel).refundTxid, 'true-refund');
      },
    );
  });

  group('restore recoverability', () {
    const masterKey = SwapMasterKeyModel(
      xprv: 'xprv',
      xpub: 'xpub',
      network: 'bitcoin',
      mnemonic: 'ab cd',
      fingerprint: 'f00dbabe',
    );

    frb.RestoredSwapSummary summary({
      frb.SwapType kind = frb.SwapType.chain,
      String status = 'transaction.refunded',
      bool recoverable = false,
      String from = 'BTC',
      String to = 'L-BTC',
    }) => frb.RestoredSwapSummary(
      id: 'rSwap1234567',
      kind: kind,
      status: status,
      createdAt: BigInt.from(1750000000),
      from: from,
      to: to,
      amount: BigInt.from(50000),
      recoverable: recoverable,
    );

    void stubSummaries(frb.RestoredSwapSummary s) {
      when(() => boltz.getSwapMasterKey(environment: any(named: 'environment')))
          .thenAnswer((_) async => masterKey);
      when(
        () => boltz.restoreSwapSummaries(
          swapMasterKey: any(named: 'swapMasterKey'),
        ),
      ).thenAnswer((_) async => [s]);
    }

    setUpAll(() => registerFallbackValue(masterKey));

    test('our lockup in flight is paid, never claimable', () async {
      for (final kind in [frb.SwapType.submarine, frb.SwapType.chain]) {
        for (final status in ['transaction.mempool', 'transaction.confirmed']) {
          stubSummaries(summary(kind: kind, status: status));

          final restored = await repo().restoreSwaps(
            environment: NetworkEnv.mainnet,
          );

          expect(
            restored.single.status,
            SwapStatus.paid,
            reason: '$kind $status',
          );
        }
      }
    });

    test(
      'a reverse swap with Boltz\'s lockup in flight is claimable',
      () async {
        stubSummaries(
          summary(kind: frb.SwapType.reverse, status: 'transaction.mempool'),
        );

        final restored = await repo().restoreSwaps(
          environment: NetworkEnv.mainnet,
        );

        expect(restored.single.status, SwapStatus.claimable);
      },
    );

    test(
      'restoreSwaps logs operational status without leaking swap metadata',
      () async {
        final previousLogger = log;
        final previousSwapsLog = swapsLog;
        final recorder = _RecordingLogger();
        log = recorder;
        swapsLog = const BullSwapsLog();
        addTearDown(() {
          swapsLog = previousSwapsLog;
          log = previousLogger;
        });

        const canaryId = 'canary-swap-id-4242';
        const canaryAmount = 123456789;
        const canaryCreatedAt = 1750099887;
        const canaryFrom = 'CANARY_FROM';
        const canaryTo = 'CANARY_TO';
        stubSummaries(
          frb.RestoredSwapSummary(
            id: canaryId,
            kind: frb.SwapType.reverse,
            status: 'transaction.mempool',
            createdAt: BigInt.from(canaryCreatedAt),
            from: canaryFrom,
            to: canaryTo,
            amount: BigInt.from(canaryAmount),
            recoverable: true,
          ),
        );

        final restored = await repo().restoreSwaps(
          environment: NetworkEnv.mainnet,
        );
        expect(restored.single.id, canaryId);
        expect(restored.single.amountSat, canaryAmount);
        expect(restored.single.recoverable, isTrue);

        final combined = recorder.messages.join('\n');
        expect(combined, contains('SWAP_RESTORE:'));
        expect(combined, contains('kind=reverse'));
        expect(combined, contains('boltzStatus=transaction.mempool'));
        expect(combined, contains('recoverable=true'));
        expect(combined, isNot(contains(masterKey.fingerprint)));
        expect(combined, isNot(contains(canaryId)));
        expect(combined, isNot(contains('$canaryAmount')));
        expect(combined, isNot(contains('$canaryCreatedAt')));
        expect(combined, isNot(contains(canaryFrom)));
        expect(combined, isNot(contains(canaryTo)));
      },
    );

    test('trusts a positive boltz verdict', () async {
      stubSummaries(summary(recoverable: true));

      final restored = await repo().restoreSwaps(
        environment: NetworkEnv.mainnet,
      );

      expect(restored.single.recoverable, isTrue);
    });

    test('a chain swap boltz marked transaction.refunded stays rescuable '
        '(boltz refunded ITS side; ours may be unspent)', () async {
      stubSummaries(summary(status: 'transaction.refunded'));

      final restored = await repo().restoreSwaps(
        environment: NetworkEnv.mainnet,
      );

      expect(restored.single.recoverable, isTrue);
    });

    test(
      'a chain swap in swap.refunded is also floored to rescuable',
      () async {
        stubSummaries(summary(status: 'swap.refunded'));

        final restored = await repo().restoreSwaps(
          environment: NetworkEnv.mainnet,
        );

        expect(restored.single.recoverable, isTrue);
      },
    );

    test('a claimed chain swap keeps boltz\'s negative verdict', () async {
      stubSummaries(summary(status: 'transaction.claimed'));

      final restored = await repo().restoreSwaps(
        environment: NetworkEnv.mainnet,
      );

      expect(restored.single.recoverable, isFalse);
    });

    test('a refunded submarine keeps boltz\'s negative verdict '
        '(refunded means OUR lockup came back)', () async {
      stubSummaries(
        summary(
          kind: frb.SwapType.submarine,
          status: 'transaction.refunded',
          to: 'BTC',
        ),
      );

      final restored = await repo().restoreSwaps(
        environment: NetworkEnv.mainnet,
      );

      expect(restored.single.recoverable, isFalse);
    });

    test('a reverse swap is never floored', () async {
      stubSummaries(
        summary(kind: frb.SwapType.reverse, status: 'invoice.settled'),
      );

      final restored = await repo().restoreSwaps(
        environment: NetworkEnv.mainnet,
      );

      expect(restored.single.recoverable, isFalse);
    });

    test('a non-resolved status keeps boltz\'s negative verdict', () async {
      stubSummaries(summary(status: 'swap.created'));

      final restored = await repo().restoreSwaps(
        environment: NetworkEnv.mainnet,
      );

      expect(restored.single.recoverable, isFalse);
    });
  });

  group('swap key index reservation', () {
    const masterKey = SwapMasterKeyModel(
      xprv: 'xprv',
      xpub: 'xpub',
      network: 'bitcoin',
      mnemonic: 'ab cd',
      fingerprint: 'f00dbabe',
    );

    const chainWallets = [
      SwapWalletInfo(id: 'w-btc', isLiquid: false, isDefault: true),
      SwapWalletInfo(id: 'w-liquid', isLiquid: true, isDefault: true),
    ];

    SwapModel storedChain({required int keyIndex, required bool recovered}) =>
        SwapModel.chain(
          id: 'stored-$keyIndex',
          type: SwapType.bitcoinToLiquid.name,
          status: 'refundable',
          network: swapNetworkForType(
            SwapType.bitcoinToLiquid,
            NetworkEnv.mainnet,
          ).persistenceCode,
          keyIndex: keyIndex,
          creationTime: DateTime(2026, 7).millisecondsSinceEpoch,
          sendWalletId: 'w-btc',
          paymentAddress: 'bc1lockup',
          paymentAmount: 100000,
          recovered: recovered,
        );

    void stubCreation({
      required int? storedCounter,
      required int localTop,
      bool rescued = true,
    }) {
      when(() => boltz.getSwapMasterKey(environment: any(named: 'environment')))
          .thenAnswer((_) async => masterKey);
      when(() => storage.getSwapKeyIndex(any()))
          .thenAnswer((_) async => storedCounter);
      when(() => storage.reserveSwapKeyIndex(any(), any(), any())).thenAnswer(
        (invocation) async => invocation.positionalArguments[2] as int,
      );
      when(
        () => storage.fetchAll(
          walletId: any(named: 'walletId'),
          networks: any(named: 'networks'),
        ),
      ).thenAnswer(
        (_) async => [storedChain(keyIndex: localTop, recovered: rescued)],
      );
      when(
        () => boltz.nextSwapIndex(swapMasterKey: any(named: 'swapMasterKey')),
      ).thenAnswer((_) async => 0);
      when(
        () => boltz.swapMasterKeyReady(
          walletFingerprint: any(named: 'walletFingerprint'),
          environment: any(named: 'environment'),
        ),
      ).thenAnswer((_) async => true);
      when(() => boltz.getBtcToLbtcChainSwapLimits())
          .thenAnswer((_) async => (25000, 1000000));
      when(() => boltz.getSwapFees(SwapType.bitcoinToLiquid))
          .thenAnswer((_) async => const SwapFees());
      when(
        () => boltz.createBtcToLbtcChainSwap(
          sendWalletId: any(named: 'sendWalletId'),
          index: any(named: 'index'),
          amountSat: any(named: 'amountSat'),
          environment: any(named: 'environment'),
          btcElectrum: any(named: 'btcElectrum'),
          lbtcElectrum: any(named: 'lbtcElectrum'),
          receiveWalletId: any(named: 'receiveWalletId'),
          externalRecipientAddress: any(named: 'externalRecipientAddress'),
        ),
      ).thenAnswer((_) async => chainModel());
    }

    Future<int> createAndCaptureIndex() async {
      final created = await repo(wallets: chainWallets)
          .createBitcoinToLiquidSwap(
            sendWalletId: 'w-btc',
            amountSat: 30000,
            destination: const ToWallet('w-liquid'),
          );
      expect(created, isA<Ok<ChainSwap, SwapsFailure>>());
      return verify(
            () => boltz.createBtcToLbtcChainSwap(
              sendWalletId: any(named: 'sendWalletId'),
              index: captureAny(named: 'index'),
              amountSat: any(named: 'amountSat'),
              environment: any(named: 'environment'),
              btcElectrum: any(named: 'btcElectrum'),
              lbtcElectrum: any(named: 'lbtcElectrum'),
              receiveWalletId: any(named: 'receiveWalletId'),
              externalRecipientAddress: any(named: 'externalRecipientAddress'),
            ),
          ).captured.single
          as int;
    }

    test('a counter lagging behind a rescued swap is bumped past it '
        '(keyIndex-reuse regression)', () async {
      // A rescue imported a chain swap at index 7 (occupying 7 and 8)
      // without advancing the counter, which still says 5.
      stubCreation(storedCounter: 5, localTop: 7);

      final index = await createAndCaptureIndex();

      expect(index, 9);
      verify(() => storage.reserveSwapKeyIndex('f00dbabe', 2, 9)).called(1);
    });

    test('a rescued swap whose row no longer decodes still counts', () async {
      stubCreation(storedCounter: 5, localTop: 7);
      when(
        () => storage.fetchAll(
          walletId: any(named: 'walletId'),
          networks: any(named: 'networks'),
        ),
      ).thenAnswer(
        (_) async => [
          (storedChain(keyIndex: 7, recovered: true) as ChainSwapModel)
              .copyWith(status: 'limbo'),
        ],
      );

      expect(await createAndCaptureIndex(), 9);
    });

    test('a counter ahead of local swaps is used as-is', () async {
      stubCreation(storedCounter: 10, localTop: 7);

      final index = await createAndCaptureIndex();

      expect(index, 10);
      verify(() => storage.reserveSwapKeyIndex('f00dbabe', 2, 10)).called(1);
    });

    test('a swap from before 6.12 does not raise the next index', () async {
      stubCreation(storedCounter: 3, localTop: 150, rescued: false);

      final index = await createAndCaptureIndex();

      expect(index, 3);
      verify(() => storage.reserveSwapKeyIndex('f00dbabe', 2, 3)).called(1);
    });

    test('an unset counter seeds past both boltz and local swaps', () async {
      stubCreation(storedCounter: null, localTop: 7);

      final index = await createAndCaptureIndex();

      expect(index, 9);
      verify(() => storage.reserveSwapKeyIndex('f00dbabe', 2, 9)).called(1);
    });

    test('an unset counter seeds past a higher remote index', () async {
      stubCreation(storedCounter: null, localTop: 7);
      when(
        () => boltz.nextSwapIndex(swapMasterKey: any(named: 'swapMasterKey')),
      ).thenAnswer((_) async => 21);

      expect(await createAndCaptureIndex(), 21);
      verify(() => storage.reserveSwapKeyIndex('f00dbabe', 2, 21)).called(1);
    });

    test(
      'an unreadable counter refuses the swap instead of reseeding',
      () async {
        stubCreation(storedCounter: null, localTop: 7);
        when(() => storage.getSwapKeyIndex(any()))
            .thenThrow(Exception('keychain locked'));

        final created = await repo(wallets: chainWallets)
            .createBitcoinToLiquidSwap(
              sendWalletId: 'w-btc',
              amountSat: 30000,
              destination: const ToWallet('w-liquid'),
            );

        expect(created, isA<Err<ChainSwap, SwapsFailure>>());
        verifyNever(
          () => boltz.nextSwapIndex(swapMasterKey: any(named: 'swapMasterKey')),
        );
        verifyNever(() => storage.reserveSwapKeyIndex(any(), any(), any()));
      },
    );
  });

  group('reconcileLockupTxid (crash-window backfill)', () {
    test(
      'returns a chain swap that already has a sendTxid untouched',
      () async {
        final swap = chainSwap(sendTxid: 'already-there');

        final result = await repo().reconcileLockupTxid(swap);

        expect(identical(result, swap), isTrue);
        verifyNever(() => boltz.fetchChainSwap(any(), any()));
      },
    );

    test(
      'fails safe (returns the swap) when the secure blob is gone',
      () async {
        final swap = chainSwap(sendTxid: null);
        when(() => boltz.fetchChainSwap(any(), any())).thenThrow(
          SwapsException('no secure-storage blob for swap ${swap.id}'),
        );

        final result = await repo().reconcileLockupTxid(swap);

        expect(result.txId, isNull);
        verifyNever(() => storage.store(any()));
      },
    );
  });

  group('lightning send creation', () {
    const btcWallets = [
      SwapWalletInfo(id: 'w-btc', isLiquid: false, isDefault: true),
    ];

    SwapModel lnSend(String id, {String status = 'pending', String? type}) =>
        SwapModel.lnSend(
          id: id,
          type: type ?? SwapType.bitcoinToLightning.name,
          status: status,
          network: swapNetworkForType(
            SwapType.values.byName(type ?? SwapType.bitcoinToLightning.name),
            NetworkEnv.mainnet,
          ).persistenceCode,
          keyIndex: 0,
          creationTime: 1,
          sendWalletId: 'w-btc',
          paymentAddress: 'bc1plockup',
          paymentAmount: 51000,
          invoice: 'LNBC1INVOICE',
        );

    test('finds only the pending swap of the same direction', () async {
      when(
        () => storage.fetchAll(
          walletId: 'w-btc',
          networks: any(named: 'networks'),
        ),
      ).thenAnswer(
        (_) async => [
          lnSend('paidSwap0001', status: 'paid'),
          lnSend('liquidSwap01', type: SwapType.liquidToLightning.name),
          lnSend('pendingSwap1'),
        ],
      );

      final found = await repo().getSendSwapByInvoice(
        invoice: 'lnbc1invoice',
        walletId: 'w-btc',
        type: SwapType.bitcoinToLightning,
      );

      expect(found?.id, 'pendingSwap1');
    });

    test('reuses the pending swap for the same invoice', () async {
      final pending = lnSend('pendingSwap1');
      when(
        () => storage.fetchAll(
          walletId: 'w-btc',
          networks: any(named: 'networks'),
        ),
      ).thenAnswer((_) async => [pending]);
      when(() => boltz.reconcileSwaps(['pendingSwap1']))
          .thenAnswer((_) async {});
      when(() => storage.fetchUnique(any(), 'pendingSwap1'))
          .thenAnswer((_) async => pending);

      final created = await repo(wallets: btcWallets)
          .createBitcoinToLightningSwap(
            walletId: 'w-btc',
            invoice: 'lnbc1invoice',
          );

      expect(
        created,
        isA<Ok<LnSendSwap, SwapsFailure>>().having(
          (ok) => ok.value.id,
          'id',
          'pendingSwap1',
        ),
      );
      verify(() => boltz.reconcileSwaps(['pendingSwap1'])).called(1);
      verifyNever(() => boltz.decodeInvoice(any()));
    });

    test('refuses while the invoice\'s swap turns out funded', () async {
      when(
        () => storage.fetchAll(
          walletId: 'w-btc',
          networks: any(named: 'networks'),
        ),
      ).thenAnswer((_) async => [lnSend('pendingSwap1')]);
      when(() => boltz.reconcileSwaps(['pendingSwap1']))
          .thenAnswer((_) async {});
      when(() => storage.fetchUnique(any(), 'pendingSwap1'))
          .thenAnswer((_) async => lnSend('pendingSwap1', status: 'paid'));

      final created = await repo(wallets: btcWallets)
          .createBitcoinToLightningSwap(
            walletId: 'w-btc',
            invoice: 'lnbc1invoice',
          );

      expect(created, isA<Err<LnSendSwap, SwapsFailure>>());
      verifyNever(() => boltz.decodeInvoice(any()));
    });

    test('refuses an invoice outside the submarine limits', () async {
      when(
        () => storage.fetchAll(
          walletId: 'w-btc',
          networks: any(named: 'networks'),
        ),
      ).thenAnswer((_) async => []);
      when(() => boltz.decodeInvoice('lnbc1invoice'))
          .thenAnswer((_) async => (2000000, false, null, null));
      when(() => boltz.getBtcSubmarineSwapLimits())
          .thenAnswer((_) async => (25000, 1000000));
      when(() => boltz.getSwapFees(SwapType.bitcoinToLightning))
          .thenAnswer((_) async => const SwapFees());

      final created = await repo(wallets: btcWallets)
          .createBitcoinToLightningSwap(
            walletId: 'w-btc',
            invoice: 'lnbc1invoice',
          );

      expect(
        created,
        isA<Err<LnSendSwap, SwapsFailure>>().having(
          (err) => err.failure,
          'failure',
          isA<SwapsAmountOutOfLimitsFailure>(),
        ),
      );
    });

    test('refuses a wallet on the other chain', () async {
      final created = await repo(
        wallets: btcWallets,
      ).createLiquidToLightningSwap(walletId: 'w-btc', invoice: 'lnbc1invoice');

      expect(created, isA<Err<LnSendSwap, SwapsFailure>>());
      verifyNever(
        () => storage.fetchAll(
          walletId: any(named: 'walletId'),
          networks: any(named: 'networks'),
        ),
      );
    });
  });

  /// Boltz is reported unavailable only on an explicitly classified creation
  /// request outage: the request itself got no answer, or Boltz answered with
  /// a 5xx. Boltz's create call re-checks the quote and records the swap before
  /// it answers, so any other failure once the request leaves the device is
  /// unconfirmed, and a preflight failure is never an outage because the
  /// request was never tried. These doubles model that contract: they are the
  /// datasource, they do not re-derive a phase of their own.
  group('creation failure boundary', () {
    const masterKey = SwapMasterKeyModel(
      xprv: 'xprv',
      xpub: 'xpub',
      network: 'bitcoin',
      mnemonic: 'ab cd',
      fingerprint: 'cafe0001',
    );
    const liquidWallets = [
      SwapWalletInfo(id: 'w-liquid', isLiquid: true, isDefault: true),
    ];

    BoltzApiException noAnswer() =>
        BoltzApiException(kind: 'HTTP', message: 'Failed to send request');

    void stubPreflight() {
      when(() => boltz.getSwapMasterKey(environment: any(named: 'environment')))
          .thenAnswer((_) async => masterKey);
      when(() => storage.getSwapKeyIndex(any())).thenAnswer((_) async => 0);
      when(() => storage.reserveSwapKeyIndex(any(), any(), any())).thenAnswer(
        (invocation) async => invocation.positionalArguments[2] as int,
      );
      when(
        () => boltz.swapMasterKeyReady(
          walletFingerprint: any(named: 'walletFingerprint'),
          environment: any(named: 'environment'),
        ),
      ).thenAnswer((_) async => true);
      when(() => boltz.getLbtcReverseSwapLimits())
          .thenAnswer((_) async => (1000, 1000000));
      when(() => boltz.getSwapFees(SwapType.lightningToLiquid))
          .thenAnswer((_) async => const SwapFees());
    }

    void stubCreateThrows(Object error) {
      when(
        () => boltz.createLBtcReverseSwap(
          walletId: 'w-liquid',
          index: 0,
          outAmount: 100000,
          environment: NetworkEnv.mainnet,
          electrum: _PassthroughElectrum.connection,
          magicRouteHintAddress: 'addr-of-w-liquid',
          description: null,
        ),
      ).thenThrow(error);
    }

    Future<SwapsFailure> createLiquidReceive() async {
      final created = await repo(wallets: liquidWallets)
          .createLightningToLiquidSwap(walletId: 'w-liquid', amountSat: 100000);
      return (created as Err<LnReceiveSwap, SwapsFailure>).failure;
    }

    test('preflight unavailability is a network failure', () async {
      stubPreflight();
      when(() => boltz.getLbtcReverseSwapLimits()).thenThrow(noAnswer());

      final failure = await createLiquidReceive();

      expect(failure, isA<SwapsNetworkFailure>());
    });

    test('a preflight creation failure is a network failure', () async {
      stubPreflight();
      stubCreateThrows(SwapCreationPreflightException(noAnswer()));

      final failure = await createLiquidReceive();

      expect(failure, isA<SwapsNetworkFailure>());
    });

    test('an unconfirmed creation stays unconfirmed', () async {
      stubPreflight();
      stubCreateThrows(
        const SwapCreationUnconfirmedException('no answer to the request'),
      );

      final failure = await createLiquidReceive();

      expect(failure, isA<SwapsBoltzCreationUnconfirmedFailure>());
    });

    test('a created swap whose quote re-check fails is unconfirmed', () async {
      stubPreflight();

      /// Boltz created the swap; the fee re-check that follows it got no
      /// answer. The swap exists, so another creation would make a second one.
      stubCreateThrows(
        const SwapCreationUnconfirmedException('quote re-check got no answer'),
      );

      final failure = await createLiquidReceive();

      expect(failure, isA<SwapsBoltzCreationUnconfirmedFailure>());
    });

    test('a failure the datasource left unclassified is unconfirmed', () async {
      stubPreflight();

      /// Last-resort guard: an engine path that forgets to mark its phase
      /// must still not be read as proof that no swap exists.
      stubCreateThrows(noAnswer());

      final failure = await createLiquidReceive();

      expect(failure, isA<SwapsBoltzCreationUnconfirmedFailure>());
    });

    test(
      'a raw server error the datasource left unclassified stays unconfirmed',
      () async {
        stubPreflight();
        stubCreateThrows(
          BoltzApiException(
            kind: 'HTTPStatusNotSuccess',
            statusCode: 503,
            message: 'HTTP Status Not Success: 503, {"error":"down"}',
          ),
        );

        final failure = await createLiquidReceive();

        expect(failure, isA<SwapsBoltzCreationUnconfirmedFailure>());
      },
    );

    test('a classified creation outage is Boltz unavailable', () async {
      stubPreflight();
      stubCreateThrows(
        const SwapCreationUnavailableException('Failed to send request'),
      );

      final failure = await createLiquidReceive();

      expect(failure, isA<SwapsBoltzUnavailableFailure>());
      expect(failure.logMessage, 'Failed to send request');
    });

    test('a refusal from Boltz keeps its own meaning', () async {
      stubPreflight();
      stubCreateThrows(
        BoltzApiException(
          kind: 'HTTPStatusNotSuccess',
          statusCode: 400,
          message:
              'HTTP Status Not Success: 400 Bad Request, '
              '{"error":"invoice expiry too short"}',
        ),
      );

      final failure = await createLiquidReceive();

      expect(failure, isA<SwapsInvoiceExpiryTooShortFailure>());
    });
  });

  group('privacy log redaction', () {
    const knownBoltzStatuses = [
      'swap.created',
      'swap.expired',
      'swap.refunded',
      'swap.error',
      'transaction.mempool',
      'transaction.claim.pending',
      'transaction.claimed',
      'transaction.confirmed',
      'transaction.refunded',
      'transaction.failed',
      'transaction.lockupFailed',
      'transaction.server.mempool',
      'transaction.server.confirmed',
      'transaction.direct',
      'invoice.set',
      'invoice.pending',
      'invoice.paid',
      'invoice.failedToPay',
      'invoice.settled',
      'invoice.expired',
      'minerfee.paid',
    ];

    test('restoreSwaps allowlists all 21 Boltz statuses, rejects unknown status with newline, and omits master key network', () async {
      final previousLogger = log;
      final previousSwapsLog = swapsLog;
      final recorder = _RecordingLogger();
      log = recorder;
      swapsLog = const BullSwapsLog();
      addTearDown(() {
        swapsLog = previousSwapsLog;
        log = previousLogger;
      });

      const masterKey = SwapMasterKeyModel(
        xprv: 'xprv-canary',
        xpub: 'xpub-canary',
        mnemonic: 'mnemonic-canary',
        fingerprint: 'fp-canary-1111',
        network: 'canary-network-string',
      );
      when(() => boltz.getSwapMasterKey(environment: any(named: 'environment')))
          .thenAnswer((_) async => masterKey);

      const unknownStatusCanary = 'evil.status\ncanary-injected-line';
      when(
        () => boltz.restoreSwapSummaries(
          swapMasterKey: any(named: 'swapMasterKey'),
        ),
      ).thenAnswer(
        (_) async => [
          for (final status in knownBoltzStatuses)
            frb.RestoredSwapSummary(
              id: 'canary-id-$status',
              kind: frb.SwapType.reverse,
              status: status,
              createdAt: BigInt.from(1750099887),
              from: 'BTC',
              to: 'L-BTC',
              amount: BigInt.from(50000),
              recoverable: false,
            ),
          frb.RestoredSwapSummary(
            id: 'canary-id-unknown',
            kind: frb.SwapType.reverse,
            status: unknownStatusCanary,
            createdAt: BigInt.from(1750099887),
            from: 'BTC',
            to: 'L-BTC',
            amount: BigInt.from(50000),
            recoverable: false,
          ),
        ],
      );

      final restored = await repo().restoreSwaps(
        environment: NetworkEnv.mainnet,
      );

      expect(restored.last.status, SwapStatus.pending);

      final combined = recorder.messages.join('\n');
      expect(combined, isNot(contains('evil.status')));
      expect(combined, isNot(contains('canary-injected-line')));
      expect(combined, isNot(contains('network=')));
      expect(combined, isNot(contains(masterKey.network)));
      expect(combined, isNot(contains(masterKey.fingerprint)));
      expect(combined, contains('SWAP_RESTORE: master key loaded'));

      for (final status in knownBoltzStatuses) {
        expect(combined, contains('boltzStatus=$status'));
      }
      expect(combined, contains('boltzStatus=unknown'));
    });

    test('restore skipped, master key storage, and rescue omit swap ids, fingerprints, wallet ids, and raw errors', () async {
      final previousLogger = log;
      final previousSwapsLog = swapsLog;
      final recorder = _RecordingLogger();
      log = recorder;
      swapsLog = const BullSwapsLog();
      addTearDown(() {
        swapsLog = previousSwapsLog;
        log = previousLogger;
      });

      const canarySkippedId = 'canary-skipped-swap-id';
      const canarySkippedError = 'canary-skipped-raw-error';
      const canaryRescuedId = 'canary-rescued-swap-id';
      const canaryWalletId = 'canary-wallet-id-7777';

      when(
        () => boltz.swapMasterKeyReady(
          walletFingerprint: any(named: 'walletFingerprint'),
          environment: any(named: 'environment'),
        ),
      ).thenAnswer((_) async => false);
      when(
        () => boltz.storeSwapMasterKey(
          key: any(named: 'key'),
          environment: any(named: 'environment'),
        ),
      ).thenAnswer((_) async {});
      when(() => boltz.getSwapMasterKey(environment: any(named: 'environment')))
          .thenAnswer(
            (_) async => const SwapMasterKeyModel(
              xprv: 'xprv',
              xpub: 'xpub',
              mnemonic: 'ab cd',
              fingerprint: 'cafe0001',
              network: 'mainnet',
            ),
          );
      when(
        () => boltz.restoreBtcLnSwaps(
          swapMasterKey: any(named: 'swapMasterKey'),
          electrumUrl: any(named: 'electrumUrl'),
        ),
      ).thenAnswer(
        (_) async => frb.RestoredBtcLnSwaps(
          swaps: const [],
          skipped: [
            const frb.SkippedRestoreSwap(
              id: canarySkippedId,
              error: canarySkippedError,
            ),
          ],
        ),
      );

      final repository = repo(
        wallets: const [
          SwapWalletInfo(
            id: canaryWalletId,
            isLiquid: false,
            isDefault: true,
            fingerprint: 'f00dbabe',
          ),
        ],
      );

      final result = await repository.rescue(
        RestoredSwap(
          environment: NetworkEnv.mainnet,
          id: canaryRescuedId,
          kind: RestoredSwapKind.lightningReceive,
          status: SwapStatus.claimable,
          recoverable: true,
          amountSat: 50000,
          createdAt: DateTime.utc(2026, 7),
          fromAsset: 'BTC',
          toAsset: 'BTC',
        ),
        walletId: canaryWalletId,
      );
      expect(
        result,
        isA<Err<Swap, SwapsFailure>>().having(
          (e) => e.failure,
          'failure',
          isA<SwapsNotRestorableFailure>(),
        ),
      );

      final combined = [
        ...recorder.messages,
        ...recorder.errors.map((e) => '$e'),
      ].join('\n');
      expect(combined, isNot(contains('f00dbabe')));
      expect(combined, isNot(contains(canaryWalletId)));
      expect(combined, isNot(contains(canaryRescuedId)));
      expect(combined, isNot(contains(canarySkippedId)));
      expect(combined, isNot(contains(canarySkippedError)));
      expect(combined, contains('SWAPS: swap master key stored'));
      expect(combined, contains('SWAPS: rescuing swap kind=lightningReceive'));
      expect(combined, contains('SWAP_RESTORE: skipped non-rebuildable swap'));
    });

    test('claim fastestFee failure and outspend recovery omit swap id, txid, and raw error', () async {
      final previousLogger = log;
      final previousSwapsLog = swapsLog;
      final recorder = _RecordingLogger();
      log = recorder;
      swapsLog = const BullSwapsLog();
      addTearDown(() {
        swapsLog = previousSwapsLog;
        log = previousLogger;
      });

      const canaryFeeError = 'canary-fee-api-error-url-https://secret.local';
      const canaryClaimSpenderTxid = 'canary-claim-spender-txid-8888';
      final swapModel = chainModel(
        status: 'claimable',
        type: SwapType.liquidToBitcoin,
      );
      when(() => storage.fetchUnique(any(), any()))
          .thenAnswer((_) async => swapModel);
      when(
        () => boltz.getChainClaimTxSize(
          swapId: any(named: 'swapId'),
          claimAddress: any(named: 'claimAddress'),
          isCooperative: any(named: 'isCooperative'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenAnswer((_) async => 200);
      when(
        () => boltz.claimLbtcToBtcChainSwap(
          swapId: any(named: 'swapId'),
          claimBitcoinAddress: any(named: 'claimBitcoinAddress'),
          fee: any(named: 'fee'),
          tryCooperate: any(named: 'tryCooperate'),
          acceptZeroConf: any(named: 'acceptZeroConf'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenThrow(StateError('canary-claim-broadcast-error'));
      when(
        () => boltz.checkLockupOutspends(
          swapId: any(named: 'swapId'),
          swapType: any(named: 'swapType'),
          network: any(named: 'network'),
          swapDirection: any(named: 'swapDirection'),
          isClaim: true,
        ),
      ).thenAnswer(
        (_) async => [
          SwapTxOutspendModel(
            txid: canaryClaimSpenderTxid,
            timestamp: DateTime.utc(2026, 7),
          ),
        ],
      );
      walletTxs[canaryClaimSpenderTxid] = const SwapWalletTx(
        txId: canaryClaimSpenderTxid,
        isIncoming: true,
        receivedSat: 0,
      );

      final repository = BoltzSwapRepository(
        boltz: boltz,
        environment: NetworkEnv.mainnet,
        electrum: _PassthroughElectrum(),
        lockupChain: lockupChain,
        newAddressFor: (walletId) async => Ok('bc1qclaim$walletId'),
        walletTx: (txid, {required walletId}) async => walletTxs[txid],
        walletTxs: (walletId, {bool sync = false}) async =>
            walletTxs.values.toList(),
        fastestFee: ({
          required int txSize,
          required bool isLiquid,
          required NetworkEnv environment,
        }) async => throw StateError(canaryFeeError),
        wallets: ({required NetworkEnv environment}) async => const [],
        zeroConf: () async => const ZeroConfPolicy(),
        swapMasterKeySource: ({required NetworkEnv environment}) async => null,
      );

      final result = await repository.claim(swapModel.toEntity());
      expect(
        result,
        isA<Ok<String, SwapsFailure>>().having(
          (o) => o.value,
          'value',
          canaryClaimSpenderTxid,
        ),
      );

      final combined = [
        ...recorder.messages,
        ...recorder.errors.map((e) => '$e'),
      ].join('\n');
      expect(combined, isNot(contains(canaryClaimSpenderTxid)));
      expect(combined, isNot(contains(swapModel.id)));
      expect(combined, isNot(contains(canaryFeeError)));
      expect(combined, isNot(contains('canary-claim-broadcast-error')));
      expect(
        combined,
        contains(
          'SWAPS: fee estimation unavailable op=fee_estimate category=state',
        ),
      );
      expect(
        combined,
        contains('SWAPS: claim already on-chain (verified incoming)'),
      );
    });

    test('refund and outspend failure redact LogRecord, LoggerReporter, and persisted log file', () async {
      final previousLogger = log;
      final previousSwapsLog = swapsLog;
      final tempDir = Directory.systemTemp.createTempSync(
        'swaps_privacy_logger_',
      );
      final reporter = _RecordingReporter();
      final realLogger = Logger.replace(directory: tempDir, reporter: reporter);
      log = realLogger;
      swapsLog = const BullSwapsLog();

      final records =
          <(String message, Object? error, StackTrace? stackTrace)>[];
      final subscription = realLogger.logger.logger.onRecord.listen((record) {
        records.add((record.message, record.error, record.stackTrace));
      });

      addTearDown(() async {
        await subscription.cancel();
        await realLogger.flush();
        swapsLog = previousSwapsLog;
        log = previousLogger;
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      const canaryRefundError = 'canary-refund-err-secret-uri';
      const canaryOutspendError = 'canary-outspend-err-secret-txid';
      final refundException = StateError(canaryRefundError);
      final outspendException = StateError(canaryOutspendError);

      when(
        () => boltz.refundLbtcToBtcChainSwap(
          swapId: any(named: 'swapId'),
          refundLiquidAddress: any(named: 'refundLiquidAddress'),
          absoluteFees: any(named: 'absoluteFees'),
          tryCooperate: any(named: 'tryCooperate'),
          counterpartyElectrum: any(named: 'counterpartyElectrum'),
          electrum: any(named: 'electrum'),
        ),
      ).thenThrow(refundException);
      when(
        () => boltz.checkLockupOutspends(
          swapId: any(named: 'swapId'),
          swapType: any(named: 'swapType'),
          network: any(named: 'network'),
          swapDirection: any(named: 'swapDirection'),
          isClaim: false,
        ),
      ).thenThrow(outspendException);

      final swap = chainSwap();
      await expectLater(repo().refund(swap), throwsA(isA<SwapsException>()));
      await swapsLog.flush();

      final persisted = realLogger.logsFile.readAsStringSync();
      expect(persisted, isNot(contains(canaryRefundError)));
      expect(persisted, isNot(contains(canaryOutspendError)));

      // Check the reporter independently of what the local log contains.
      expect(reporter.errorReports, isNotEmpty);
      for (final report in reporter.errorReports) {
        expect(report.message, 'SWAPS: engine failure');
        expect(report.category, ReportCategory.error);
        expect(report.exception, isNot(same(refundException)));
        expect(report.exception, isNot(same(outspendException)));
        expect(report.exception, 'swaps');
      }

      final recordMessages = records.map((r) => r.$1).join('\n');
      expect(
        recordMessages,
        contains('SWAPS: refund failed op=refund category=state'),
      );
      expect(
        recordMessages,
        contains(
          'SWAPS: outspend check failed op=outspend_check category=state',
        ),
      );
      expect(
        persisted,
        contains('SWAPS: refund failed op=refund category=state'),
      );
      expect(
        persisted,
        contains(
          'SWAPS: outspend check failed op=outspend_check category=state',
        ),
      );

      // Absence assertions across all three channels.
      final allText = [
        for (final r in records) '${r.$1}\n${r.$2}\n${r.$3}',
        for (final report in reporter.errorReports)
          '${report.message}\n${report.exception}\n${report.stackTrace}',
        persisted,
      ].join('\n');
      expect(allText, isNot(contains(swap.id)));
      expect(allText, isNot(contains(canaryRefundError)));
      expect(allText, isNot(contains(canaryOutspendError)));
      expect(allText, isNot(contains('lq1refund')));
      expect(allText, isNot(contains('lockup-txid')));
    });
  });
}

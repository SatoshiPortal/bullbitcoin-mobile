import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, Network, NetworkEnv, NetworkPersistenceCode;
import 'package:rust_bindings/boltz.dart' as native;
import 'package:swaps/src/data/boltz_api.dart';
import 'package:swaps/src/util.dart';
import 'package:swaps/swaps.dart';
import 'package:test/test.dart';

class _Storage extends Mock implements SwapStorage {}

class _BtcSwap extends Mock implements native.BtcLnSwap {}

String _identityBlob(String blob) => blob;

void main() {
  late _Storage storage;
  late _BtcSwap handle;
  late BoltzDatasource api;
  late SwapModel row;
  late List<SwapModel> stores;

  final unmarked = SwapModel.lnReceive(
    id: 's',
    type: SwapType.lightningToBitcoin.name,
    status: SwapStatus.claimable.name,
    network: BitcoinNetwork.testnet.persistenceCode,
    keyIndex: 0,
    creationTime: 0,
    receiveWalletId: 'receive-wallet',
    invoice: 'lnbc',
  );

  setUpAll(() {
    registerFallbackValue(BitcoinNetwork.testnet);
    registerFallbackValue(<Network>{});
    registerFallbackValue(_identityBlob);
    registerFallbackValue(const native.TxFee.relative(1));
    registerFallbackValue(unmarked);
  });

  void stubClaim(Future<native.ClaimTx> Function() answer) => when(
    () => handle.claim(
      outAddress: any(named: 'outAddress'),
      minerFee: any(named: 'minerFee'),
      tryCooperate: any(named: 'tryCooperate'),
      preimageSent: any(named: 'preimageSent'),
      acceptZeroConf: any(named: 'acceptZeroConf'),
      electrumSettings: any(named: 'electrumSettings'),
    ),
  ).thenAnswer((_) => answer());

  Future<PendingClaim> claim() => api.claimBtcReverseSwap(
    swapId: 's',
    claimAddress: 'tb1qclaim',
    fee: const native.TxFee.relative(2),
    tryCooperate: true,
    acceptZeroConf: true,
  );

  setUp(() {
    storage = _Storage();
    handle = _BtcSwap();
    row = unmarked;
    stores = [];
    when(() => storage.fetchUnique(any(), 's')).thenAnswer((_) async => row);
    when(() => storage.store(any())).thenAnswer((inv) async {
      row = inv.positionalArguments.first as SwapModel;
      stores.add(row);
    });
    when(() => storage.fetchBtcLnSwap(any(), 's', onLoad: any(named: 'onLoad')))
        .thenAnswer((_) async => handle);
    when(() => storage.mutate<void>(any(), 's', any())).thenAnswer(
      (inv) => (inv.positionalArguments[2] as Future<void> Function())(),
    );
    api = BoltzDatasource(
      environment: NetworkEnv.testnet,
      url: 'http://127.0.0.1:1',
      boltzStore: storage,
    );
  });

  test('a signed claim and its mark reach the row in one write, before the '
      'claim is returned', () async {
    stubClaim(
      () async => native.ClaimTx(
        txHex: 'aa',
        txid: 'bb',
        feeSat: BigInt.from(200),
        preimageSent: true,
      ),
    );
    SwapModel? rowWhenReturned;

    final signed = await claim().then((claim) {
      rowWhenReturned = row;
      return claim;
    });

    const expected = PendingClaim(
      txHex: 'aa',
      txid: 'bb',
      feeSat: 200,
      address: 'tb1qclaim',
    );
    expect(signed, expected);
    expect(stores, hasLength(1));
    final stored = rowWhenReturned!.toEntity() as LnReceiveSwap;
    expect(stored.pendingClaim, expected);
    expect(stored.preimageSent, isTrue);
    verifyNever(() => storage.storeSwapBlob(any(), any(), any()));
  });

  test('a cooperative claim that failed after the preimage went out marks '
      'the row and stores no claim', () async {
    stubClaim(
      () async => throw const native.BoltzError(
        kind: 'PreimageSent',
        message: 'preimage sent',
        causeKind: 'HTTP',
      ),
    );

    await expectLater(claim(), throwsA(isA<BoltzApiException>()));

    final stored = row.toEntity() as LnReceiveSwap;
    expect(stored.preimageSent, isTrue);
    expect(stored.pendingClaim, isNull);
  });

  test('a claim that failed before the preimage went out leaves the row '
      'alone', () async {
    stubClaim(
      () async => throw const native.BoltzError(
        kind: 'LockupNotVisible',
        message: 'not visible',
      ),
    );

    await expectLater(claim(), throwsA(isA<BoltzApiException>()));

    expect(stores, isEmpty);
  });

  test(
    'the claim is told the mark its row holds and the zero-conf choice',
    () async {
      row = (unmarked as LnReceiveSwapModel).copyWith(preimageSent: true);
      stubClaim(
        () async => native.ClaimTx(
          txHex: 'aa',
          txid: 'bb',
          feeSat: BigInt.from(200),
          preimageSent: true,
        ),
      );

      await claim();

      verify(
        () => handle.claim(
          outAddress: 'tb1qclaim',
          minerFee: any(named: 'minerFee'),
          tryCooperate: true,
          preimageSent: true,
          acceptZeroConf: true,
          electrumSettings: any(named: 'electrumSettings'),
        ),
      ).called(1);
    },
  );

  test('a swap without a row is never claimed', () async {
    when(() => storage.fetchUnique(any(), 's')).thenAnswer((_) async => null);

    await expectLater(claim(), throwsA(isA<SwapsException>()));

    verifyNever(
      () => handle.claim(
        outAddress: any(named: 'outAddress'),
        minerFee: any(named: 'minerFee'),
        tryCooperate: any(named: 'tryCooperate'),
        preimageSent: any(named: 'preimageSent'),
        acceptZeroConf: any(named: 'acceptZeroConf'),
        electrumSettings: any(named: 'electrumSettings'),
      ),
    );
  });
}

import 'dart:async';

import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, Network, NetworkEnv, NetworkPersistenceCode;
import 'package:rust_bindings/boltz.dart' as native;
import 'package:swaps/src/data/boltz_api.dart';
import 'package:swaps/swaps.dart';
import 'package:test/test.dart';

class _Storage extends Mock implements SwapStorage {}

class _BtcSwap extends Mock implements native.BtcLnSwap {}

String _identityBlob(String blob) => blob;

void main() {
  setUpAll(() {
    registerFallbackValue(BitcoinNetwork.testnet);
    registerFallbackValue(<Network>{});
    registerFallbackValue(_identityBlob);
    registerFallbackValue(const native.TxFee.relative(1));
  });

  late _Storage storage;
  late _BtcSwap handle;
  late BoltzDatasource api;
  late Map<String, String> blobs;

  final row = SwapModel.lnReceive(
    id: 's',
    type: SwapType.lightningToBitcoin.name,
    status: SwapStatus.claimable.name,
    network: BitcoinNetwork.testnet.persistenceCode,
    keyIndex: 0,
    creationTime: 0,
    receiveWalletId: 'receive-wallet',
    invoice: 'lnbc',
  );

  setUp(() {
    storage = _Storage();
    handle = _BtcSwap();
    blobs = {'s': '{"id":"s"}'};
    when(() => storage.fetchUnique(any(), 's')).thenAnswer((_) async => row);
    when(() => storage.fetchBtcLnSwap(any(), 's', onLoad: any(named: 'onLoad')))
        .thenAnswer((_) async => handle);
    when(() => storage.mutate<void>(any(), 's', any())).thenAnswer(
      (inv) => (inv.positionalArguments[2] as Future<void> Function())(),
    );
    when(() => storage.mutate<Null>(any(), 's', any())).thenAnswer(
      (inv) => (inv.positionalArguments[2] as Future<Null> Function())(),
    );
    when(() => storage.storedSwapBlob(any(), 's'))
        .thenAnswer((_) async => blobs['s']);
    when(() => storage.storeSwapBlob(any(), 's', any()))
        .thenAnswer((inv) async {
          blobs['s'] = inv.positionalArguments[2] as String;
        });
    api = BoltzDatasource(
      environment: NetworkEnv.testnet,
      url: 'http://127.0.0.1:1',
      boltzStore: storage,
    );
  });

  test(
    'a signed claim is stored before it is returned, then dropped',
    () async {
      when(
        () => handle.claim(
          outAddress: any(named: 'outAddress'),
          minerFee: any(named: 'minerFee'),
          tryCooperate: any(named: 'tryCooperate'),
          electrumSettings: any(named: 'electrumSettings'),
        ),
      ).thenAnswer(
        (_) async => native.ClaimTx(
          txHex: 'aa',
          txid: 'bb',
          feeSat: BigInt.from(200),
          preimageSent: true,
        ),
      );
      String? storedWhenReturned;

      final signed = await api
          .claimBtcReverseSwap(
            swapId: 's',
            claimAddress: 'tb1qclaim',
            fee: const native.TxFee.relative(2),
            tryCooperate: true,
          )
          .then((claim) {
            storedWhenReturned = blobs['s'];
            return claim;
          });

      const PendingClaim expected = (
        txHex: 'aa',
        txid: 'bb',
        feeSat: 200,
        address: 'tb1qclaim',
        failedBroadcasts: 0,
      );
      expect(signed, expected);
      expect(pendingClaimIn(storedWhenReturned), expected);
      expect(preimageSentIn(storedWhenReturned), isTrue);
      expect(await api.pendingClaim('s'), expected);

      await api.recordFailedBroadcast('s');
      expect((await api.pendingClaim('s'))?.failedBroadcasts, 1);

      await api.clearPendingClaim('s');
      expect(await api.pendingClaim('s'), isNull);
      expect(preimageSentIn(blobs['s']), isTrue);
    },
  );
}

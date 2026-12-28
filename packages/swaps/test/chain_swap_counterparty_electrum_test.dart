import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart'
    show
        BitcoinNetwork,
        LiquidNetwork,
        Network,
        NetworkEnv,
        NetworkPersistenceCode;
import 'package:rust_bindings/boltz.dart' as native;
import 'package:swaps/swaps.dart';
import 'package:test/test.dart';

import 'support/real_swap_backends.dart';

class _Storage extends Mock implements SwapStorage {}

class _ChainSwap extends Mock implements native.ChainSwap {}

const _bitcoin = ElectrumConnection(
  url: 'tcp://127.0.0.1:50000',
  validateDomain: false,
  timeout: 7,
);
const _liquid = ElectrumConnection(
  url: 'tcp://127.0.0.1:50001',
  validateDomain: true,
  timeout: 9,
);

class _Electrum extends ReproElectrumBackend {
  @override
  Future<T> run<T>({
    required bool isLiquid,
    required NetworkEnv environment,
    required Future<T> Function(ElectrumConnection) operation,
    bool Function(Object)? isTransient,
  }) => operation(isLiquid ? _liquid : _bitcoin);
}

String _identityBlob(String blob) => blob;

void main() {
  setUpAll(() {
    registerFallbackValue(<Network>{});
    registerFallbackValue(_identityBlob);
  });

  for (final btcToLbtc in [true, false]) {
    final type = btcToLbtc
        ? SwapType.bitcoinToLiquid
        : SwapType.liquidToBitcoin;
    final Network chainNetwork = btcToLbtc
        ? BitcoinNetwork.regtest
        : LiquidNetwork.regtest;
    group(type.name, () {
      late BoltzSwapRepository repository;

      setUp(() {
        final storage = _Storage();
        final chain = _ChainSwap();
        // A chain swap names its sending side first, so the stored row of a
        // liquidToBitcoin swap lives on Liquid. Both the resolved network and
        // the blob read below follow that row.
        when(() => storage.fetchUnique(any(), 'swap')).thenAnswer(
          (_) async => SwapModel.chain(
            id: 'swap',
            type: type.name,
            status: SwapStatus.pending.name,
            network: chainNetwork.persistenceCode,
            keyIndex: 0,
            creationTime: 0,
            sendWalletId: 'send-wallet',
            receiveWalletId: 'receive-wallet',
            paymentAddress: 'address',
            paymentAmount: 100000,
          ),
        );
        when(
          () => storage.fetchChainSwap(
            chainNetwork,
            'swap',
            onLoad: any(named: 'onLoad'),
          ),
        ).thenAnswer((_) async => chain);
        when(() => chain.direction).thenReturn(
          btcToLbtc
              ? native.ChainSwapDirection.btcToLbtc
              : native.ChainSwapDirection.lbtcToBtc,
        );
        // Native swaps persist host and port, including for plaintext servers.
        when(() => chain.btcElectrumUrl).thenReturn('127.0.0.1:50000');
        when(() => chain.lbtcElectrumUrl).thenReturn('127.0.0.1:50001');

        void expectElectrum(Invocation call) {
          for (final (argument, connection) in [
            (#btcElectrumSettings, _bitcoin),
            (#lbtcElectrumSettings, _liquid),
          ]) {
            final settings =
                call.namedArguments[argument] as native.ElectrumSettings;
            expect(
              settings.tls,
              isFalse,
              reason: '${call.memberName} $argument',
            );
            expect(settings.url, connection.url);
            expect(settings.validateDomain, connection.validateDomain);
            expect(settings.timeout, connection.timeout);
          }
        }

        when(
          () => chain.claimTxSize(
            outAddress: 'address',
            tryCooperate: false,
            btcElectrumSettings: any(named: 'btcElectrumSettings'),
            lbtcElectrumSettings: any(named: 'lbtcElectrumSettings'),
          ),
        ).thenAnswer((call) async {
          expectElectrum(call);
          return BigInt.one;
        });
        when(
          () => chain.refundTxSize(
            refundAddress: 'address',
            tryCooperate: true,
            btcElectrumSettings: any(named: 'btcElectrumSettings'),
            lbtcElectrumSettings: any(named: 'lbtcElectrumSettings'),
          ),
        ).thenAnswer((call) async {
          expectElectrum(call);
          return BigInt.one;
        });
        repository = BoltzSwapRepository.connect(
          url: 'http://127.0.0.1:1',
          webSocketUrl: 'ws://127.0.0.1:1',
          storage: storage,
          environment: NetworkEnv.regtest,
          electrum: _Electrum(),
          lockupChain: ReproChainBackend(),
          newAddressFor: (_) async => throw StateError('No address needed'),
          walletTx: (_, {required walletId}) async => null,
          walletTxs: (_, {bool sync = false}) async => const [],
          fastestFee: ({
            required txSize,
            required isLiquid,
            required environment,
          }) async => 1,
          wallets: ({required environment}) async => const [],
          zeroConf: () async => const ZeroConfPolicy(),
          swapMasterKeySource: ({required environment}) async => null,
        );
        addTearDown(repository.close);
      });

      test('sizes a claim with configured TCP', () async {
        expect(
          await repository.getSwapClaimTxSize(
            swapId: 'swap',
            swapType: type,
            isCooperative: false,
            claimAddressForChainSwaps: 'address',
            electrum: btcToLbtc ? _liquid : _bitcoin,
          ),
          1,
        );
      });

      test('sizes a refund with configured TCP', () async {
        expect(
          await repository.getSwapRefundTxSize(
            swapId: 'swap',
            swapType: type,
            refundAddressForChainSwaps: 'address',
            electrum: btcToLbtc ? _bitcoin : _liquid,
          ),
          1,
        );
      });
    });
  }
}

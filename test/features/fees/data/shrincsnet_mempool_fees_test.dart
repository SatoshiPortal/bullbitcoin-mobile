import 'dart:io';

import 'package:bull_tor/tor.dart';
import 'package:dio/dio.dart';
import 'package:fees/fees.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legacy_storage/coordination.dart';
import 'package:legacy_storage/legacy_storage.dart';
import 'package:mempool/mempool.dart';
import 'package:mempool/migration.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:sync/sync.dart';

class _MockDio extends Mock implements Dio {}

class _UnusedConnections extends Mock implements WalletConnectionPort {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'fresh install, tx link, and fees use hashcover.space on testnet',
    () async {
      final dir = await Directory.systemTemp.createTemp('shrincsnet-fees-');
      addTearDown(() async {
        await LifecycleAdmission.retryQuarantined();
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      FakeSecureStoragePlatform().install();
      final keys = Secrets(
        authority: unlockedSessionAuthority(),
        scratchDirectory: () async => dir.path,
      ).databaseKeys(module: 'mempool');
      final gate = NativeFileGate(File('${dir.path}/gate'));
      final p = MempoolImport(
        file: File('${dir.path}/mempool.sqlite'),
        defaultServers: const {
          BitcoinNetwork.mainnet: MempoolLegacyDefaults.bbMempoolUrlPath,
          BitcoinNetwork.testnet: MempoolLegacyDefaults.testnetMempoolUrlPath,
          LiquidNetwork.mainnet: MempoolLegacyDefaults.bbLiquidMempoolUrlPath,
          LiquidNetwork.testnet:
              MempoolLegacyDefaults.bbLiquidMempoolTestnetUrlPath,
        },
        testingKeys: keys,
        retainRuntimeStore: true,
      );
      final ex = (await gate.acquire(
        exclusive: true,
        timeout: Duration.zero,
      )) as ExclusiveAdmission;
      final owner = (await p.prepare(
        ex,
        OwnerOrigin.fresh,
      ) as Ok<PreparedOwner, Failure>).value;
      expect(await owner.initializeFresh(), isA<Ok>());
      expect(await owner.close(), isA<Ok>());
      await ex.close();
      final rt = (await gate.acquire(
        exclusive: false,
        timeout: Duration.zero,
      )) as RuntimeAdmission;
      addTearDown(rt.close);
      expect(await p.inspect(rt), isA<Ok>());
      final mempool = (openAdmittedMempool(
        participant: p,
        admission: rt,
        tor: () => throw StateError('unused'),
        torHttp: const TorHttpClientFactory(),
      ) as Ok<Mempool, Failure>).value;
      for (final (net, url) in const <(Network, String)>[
        (BitcoinNetwork.mainnet, 'mempool.bullbitcoin.com'),
        (BitcoinNetwork.testnet, 'hashcover.space'),
        (LiquidNetwork.mainnet, 'liquid.bullbitcoin.com'),
        (LiquidNetwork.testnet, 'liquid.bullbitcoin.com/testnet'),
      ]) {
        final sel = (await mempool.servers.fetch(
          network: net,
        ) as Ok<MempoolServerSelection, Failure>).value;
        expect(sel.defaultServer.url, url);
        expect(sel.defaultServer.enableSsl, isTrue);
      }
      expect(
        (await mempool.links.transaction(
          'tx123',
          network: BitcoinNetwork.testnet,
        ) as Ok<Uri, Failure>).value.toString(),
        'https://hashcover.space/tx/tx123',
      );
      final dio = _MockDio();
      final bases = <String>[];
      when(() => dio.get<dynamic>('/api/v1/fees/precise')).thenAnswer(
        (_) async =>
            Response(requestOptions: RequestOptions(), statusCode: 404),
      );
      when(() => dio.get<dynamic>('/api/v1/fees/recommended')).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(),
          statusCode: 200,
          data: const {
            'fastestFee': 1,
            'halfHourFee': 1,
            'hourFee': 1,
            'economyFee': 1,
            'minimumFee': 1,
          },
        ),
      );
      final fees = Fees.open(
        connections: _UnusedConnections(),
        mempool: mempool,
        readPreference: (_) async => null,
        writePreference: (_, _) async {},
        mempoolHttpClient: (base) => (bases..add(base)).isNotEmpty ? dio : dio,
      );
      final result = await fees.estimate(
        BitcoinNetwork.testnet,
        source: FeeSource.mempool,
      );
      expect(bases, ['https://hashcover.space']);
      expect(
        result,
        isA<Ok<FeeOptions, FeesFailure>>().having(
          (ok) => ok.value.fastest.value,
          'fastest',
          1.0,
        ),
      );
    },
  );
}

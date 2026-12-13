// Behavioral proof for the audit finding on custom mempool-server validation
// (issue #2622 fix).
//
// `fix(mempool)` compares the genesis block only for Bitcoin mainnet/testnet.
// Both Liquid networks fall into the `_ => null` branch, so a Bitcoin server
// is accepted as a Liquid fee/explorer source.
import 'dart:io';

import 'package:mempool/src/domain/mempool_failure.dart';
import 'package:mempool/src/domain/ports/mempool_tor_session_port.dart';
import 'package:mempool/src/data/http_mempool_server_validator.dart';
import 'package:primitives/primitives.dart';
import 'package:bull_tor/tor.dart';
import 'package:flutter_test/flutter_test.dart';

const _bitcoinMainnetGenesis =
    '000000000019d6689c085ae165831e934ff763ae46a2a6c172b3f1b60a8ce26f';
const _bitcoinTestnet3Genesis =
    '000000000933ea01ad0ee984209779baaec3ced90fa3f408719526f8d77f4943';
const _signetGenesis =
    '00000008819873e925422c1ff0f99f7cc9bbb232af63a077a480a3633bee1ef6';

class _NoTorSessionPort implements MempoolTorSessionPort {
  @override
  Future<MempoolTorRoute?> open({required String serverUrl}) async => null;
}

void main() {
  late HttpServer server;
  // mempool.bullbitcoin.com answers 404 here while serving the block by hash.
  var servesBlockHeight = true;
  var servedGenesis = _bitcoinMainnetGenesis;
  final requests = <String>[];

  setUp(() async {
    requests.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final path = request.uri.path;
      requests.add(path);
      request.response.statusCode = 200;
      if (path == '/api/v1/blocks/tip/height') {
        request.response.write('880000');
      } else if (path == '/api/block/$servedGenesis') {
        request.response.headers.contentType = ContentType.json;
        request.response.write('{"id":"$servedGenesis","height":0}');
      } else if (path == '/api/block-height/0' && servesBlockHeight) {
        // A Bitcoin mainnet server, whatever network the caller asked for.
        request.response.write(servedGenesis);
      } else {
        request.response.statusCode = 404;
      }
      await request.response.close();
    });
  });

  tearDown(() async {
    servesBlockHeight = true;
    servedGenesis = _bitcoinMainnetGenesis;
    await server.close(force: true);
  });

  Future<Result<void, MempoolFailure>> validate(Network network) =>
      HttpMempoolServerValidator(
        torSessionPort: _NoTorSessionPort(),
        torHttpClientFactory: const TorHttpClientFactory(),
      ).validateServer(
        url: '${server.address.address}:${server.port}',
        network: network,
        enableSsl: false,
      );

  test(
    'accepts a Bitcoin mainnet server without the block-height route',
    () async {
      servesBlockHeight = false;

      expect(
        await validate(BitcoinNetwork.mainnet),
        isA<Ok<void, MempoolFailure>>(),
      );
    },
  );

  test(
    'accepts signet genesis and rejects testnet3 genesis on testnet',
    () async {
      servedGenesis = _signetGenesis;
      expect(
        await validate(BitcoinNetwork.testnet),
        isA<Ok<void, MempoolFailure>>(),
      );
      servedGenesis = _bitcoinTestnet3Genesis;
      final result = await validate(BitcoinNetwork.testnet);
      expect(
        (result as Err).failure,
        isA<MempoolValidationNetworkMismatchFailure>(),
      );
    },
  );

  test('rejects a Bitcoin mainnet server configured as testnet', () async {
    final result = await validate(BitcoinNetwork.testnet);

    expect(
      (result as Err).failure,
      isA<MempoolValidationNetworkMismatchFailure>(),
    );
  });

  test('rejects a Bitcoin server configured as a Liquid mempool', () async {
    final validator = HttpMempoolServerValidator(
      torSessionPort: _NoTorSessionPort(),
      torHttpClientFactory: const TorHttpClientFactory(),
    );

    final result = await validator.validateServer(
      url: '${server.address.address}:${server.port}',
      network: LiquidNetwork.mainnet,
      enableSsl: false,
    );

    expect(
      result,
      isA<Err<void, MempoolFailure>>(),
      reason: 'a Bitcoin chain must not validate as a Liquid mempool server',
    );
    expect(
      (result as Err).failure,
      isA<MempoolValidationNetworkMismatchFailure>(),
    );
  });

  test('refuses an unsupported network before any request', () async {
    for (final network in <Network>[
      BitcoinNetwork.signet,
      BitcoinNetwork.regtest,
      LiquidNetwork.regtest,
    ]) {
      final result = await validate(network);

      expect(
        (result as Err).failure,
        isA<MempoolUnsupportedNetworkFailure>().having(
          (failure) => failure.network,
          'network',
          network,
        ),
      );
    }
    expect(requests, isEmpty);
  });

  test(
    'rejects a Bitcoin mainnet server configured as Liquid testnet',
    () async {
      final validator = HttpMempoolServerValidator(
        torSessionPort: _NoTorSessionPort(),
        torHttpClientFactory: const TorHttpClientFactory(),
      );

      final result = await validator.validateServer(
        url: '${server.address.address}:${server.port}',
        network: LiquidNetwork.testnet,
        enableSsl: false,
      );

      expect(result, isA<Err<void, MempoolFailure>>());
    },
  );
}

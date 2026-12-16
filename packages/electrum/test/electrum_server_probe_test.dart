import 'dart:convert';
import 'dart:io';

import 'package:electrum/electrum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

const _genesisPrefix =
    '01000000'
    '0000000000000000000000000000000000000000000000000000000000000000'
    '3ba3edfd7a7b12b27ac72c3e67768f617fc81bc3888a51323a9fb8aa4b1e5e4a';
const _mainnetHeader = '${_genesisPrefix}29ab5f49ffff001d1dac2b7c';
const _signetHeader = '${_genesisPrefix}008f4d5fae77031e8ad22203';
const _testnet3Header = '${_genesisPrefix}dae5494dffff001d1aa4ae18';

void main() {
  late ServerSocket server;
  late List<Socket> clients;

  setUp(() async {
    clients = [];
    server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  });

  tearDown(() async {
    for (final client in clients) {
      client.destroy();
    }
    await server.close();
  });

  void fake(void Function(Socket) handle) => server.listen((client) {
    clients.add(client);
    handle(client);
  });

  Future<Result<void, ElectrumFailure>> check({
    BitcoinNetwork network = BitcoinNetwork.mainnet,
    bool tls = false,
    Duration timeout = const Duration(seconds: 5),
  }) => ElectrumServerProbe.check(
    address: '${server.address.address}:${server.port}',
    enableSsl: tls,
    network: network,
    timeout: timeout,
  );

  Matcher failure(ElectrumProbeFailureKind kind) =>
      isA<Err<void, ElectrumFailure>>().having(
        (result) => result.failure,
        'failure',
        isA<ElectrumProbeFailure>().having((error) => error.kind, 'kind', kind),
      );

  void serveHeader(String header, {List<String>? methods}) {
    fake((client) {
      client
          .cast<List<int>>()
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((line) {
            final request = jsonDecode(line) as Map<String, dynamic>;
            final method = request['method'] as String;
            methods?.add(method);
            final result = switch (method) {
              'server.version' => ['Test Electrum', '1.4'],
              'blockchain.block.header' => header,
              _ => null,
            };
            if (method == 'blockchain.block.header') {
              expect(request['params'], [0]);
            }
            client.writeln(jsonEncode({'id': request['id'], 'result': result}));
          });
    });
  }

  for (final network in [BitcoinNetwork.mainnet, BitcoinNetwork.testnet]) {
    test('matches the returned Bitcoin genesis against $network', () async {
      final methods = <String>[];
      serveHeader(_mainnetHeader.toUpperCase(), methods: methods);
      final result = await check(network: network);
      expect(
        result,
        network == BitcoinNetwork.mainnet
            ? isA<Ok<void, ElectrumFailure>>()
            : failure(ElectrumProbeFailureKind.wrongNetwork),
      );
      expect(methods, ['server.version', 'blockchain.block.header']);
    });
  }

  test(
    'testnet accepts a server returning the signet genesis header',
    () async {
      serveHeader(_signetHeader);
      expect(
        await check(network: BitcoinNetwork.testnet),
        isA<Ok<void, ElectrumFailure>>(),
      );
    },
  );

  test('testnet rejects the testnet3 genesis header', () async {
    serveHeader(_testnet3Header);
    expect(
      await check(network: BitcoinNetwork.testnet),
      failure(ElectrumProbeFailureKind.wrongNetwork),
    );
  });

  test('rejects a non-Electrum reply', () async {
    fake((client) => client.listen((_) => client.writeln('HTTP/1.1 200 OK')));
    expect(await check(), failure(ElectrumProbeFailureKind.notElectrum));
  });

  test(
    'classifies a failed TLS handshake without falling back to TCP',
    () async {
      fake((client) => client.listen((_) => client.writeln('HTTP/1.1 200 OK')));
      expect(await check(tls: true), failure(ElectrumProbeFailureKind.tls));
    },
  );

  test('a silent peer runs into the overall deadline', () async {
    fake((client) => client.listen((_) {}));
    expect(
      await check(timeout: const Duration(milliseconds: 100)),
      failure(ElectrumProbeFailureKind.timeout),
    );
  });

  test('refuses an onion before trying to connect', () async {
    fake((_) => fail('The endpoint must not be reached'));
    expect(
      await ElectrumServerProbe.check(
        address:
            'mempoolhqx4isw62xs7abwphsq7ldayuidyx2v2oethdhhj6mlo2r6ad.onion.:${server.port}',
        enableSsl: false,
        network: BitcoinNetwork.mainnet,
      ),
      failure(ElectrumProbeFailureKind.onionRequiresTor),
    );
  });
}

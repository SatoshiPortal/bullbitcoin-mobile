import 'dart:convert';
import 'dart:io';

import 'package:electrum/electrum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

const _mainnetHeader =
    '0100000000000000000000000000000000000000000000000000000000000000'
    '000000003ba3edfd7a7b12b27ac72c3e67768f617fc81bc3888a51323a9fb8aa4'
    'b1e5e4a29ab5f49ffff001d1dac2b7c';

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

  for (final network in [BitcoinNetwork.mainnet, BitcoinNetwork.testnet]) {
    test('matches the returned Bitcoin genesis against $network', () async {
      final methods = <String>[];
      fake((client) {
        client
            .cast<List<int>>()
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .listen((line) {
              final request = jsonDecode(line) as Map<String, dynamic>;
              final method = request['method'] as String;
              methods.add(method);
              final result = switch (method) {
                'server.version' => ['Test Electrum', '1.4'],
                'blockchain.block.header' => _mainnetHeader.toUpperCase(),
                _ => null,
              };
              if (method == 'blockchain.block.header') {
                expect(request['params'], [0]);
              }
              client.writeln(
                jsonEncode({'id': request['id'], 'result': result}),
              );
            });
      });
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

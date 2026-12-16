import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bull_tor/tor.dart' show TorProxyEndpoint;
import 'package:electrum/src/data/electrum_socket_connector.dart';
import 'package:electrum/src/domain/electrum_failure.dart';
import 'package:electrum/src/domain/value_objects/electrum_server_url.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

/// A read-only Bitcoin Electrum check. Does not open storage, use
/// wallet SDKs, or accept untrusted TLS certificates.
abstract final class ElectrumServerProbe {
  @useResult
  static Future<Result<void, ElectrumFailure>> check({
    required String address,
    required bool enableSsl,
    required BitcoinNetwork network,
    Duration timeout = const Duration(seconds: 15),
    TorProxyEndpoint? proxy,
  }) async {
    final server = ElectrumServerUrl(address).uri;
    if (server == null ||
        !server.hasPort ||
        server.port < 1 ||
        server.port > 65535 ||
        server.path.isNotEmpty ||
        server.userInfo.isNotEmpty ||
        server.hasQuery ||
        server.hasFragment) {
      return const Err(ElectrumInvalidEndpointFailure());
    }
    if (ElectrumServerUrl.isOnionHost(server.host) && proxy == null) {
      return const Err(
        ElectrumProbeFailure(ElectrumProbeFailureKind.onionRequiresTor),
      );
    }

    final header = _genesisHeader(network);
    if (header == null) {
      return const Err(ElectrumUnsupportedNetworkFailure());
    }

    // The protocol's single deadline includes connection, handshake and both
    // requests. A socket arriving after the deadline is destroyed too.
    Socket? socket;
    var expired = false;
    Future<Result<void, ElectrumFailure>> exchange() async {
      final connection = await const ElectrumSocketConnector().connect(
        server: server.replace(scheme: enableSsl ? 'ssl' : 'tcp'),
        timeout: timeout + const Duration(seconds: 1),
        proxy: proxy,
      );
      if (expired) {
        connection.destroy();
        return const Err(
          ElectrumProbeFailure(ElectrumProbeFailureKind.timeout),
        );
      }
      socket = connection;
      final responses = StreamIterator(_readFrames(connection));
      try {
        final version = await _request(
          connection,
          responses,
          1,
          'server.version',
          ['Bull Bitcoin', '1.4'],
        );
        if (version is! List ||
            version.length != 2 ||
            version.first is! String ||
            version.last != '1.4') {
          throw const FormatException('Invalid Electrum version response');
        }
        final genesis = await _request(
          connection,
          responses,
          2,
          'blockchain.block.header',
          [0],
        );
        if (genesis is! String || !_headerPattern.hasMatch(genesis)) {
          throw const FormatException('Invalid Bitcoin header response');
        }
        if (genesis.toLowerCase() != header) {
          return const Err(
            ElectrumProbeFailure(ElectrumProbeFailureKind.wrongNetwork),
          );
        }
        return const Ok(null);
      } finally {
        await responses.cancel();
      }
    }

    try {
      return await exchange().timeout(
        timeout,
        onTimeout: () {
          expired = true;
          throw TimeoutException('Electrum probe deadline');
        },
      );
    } on TimeoutException {
      return const Err(ElectrumProbeFailure(ElectrumProbeFailureKind.timeout));
    } on TlsException {
      return const Err(ElectrumProbeFailure(ElectrumProbeFailureKind.tls));
    } on FormatException {
      return const Err(
        ElectrumProbeFailure(ElectrumProbeFailureKind.notElectrum),
      );
    } on SocketException {
      return const Err(ElectrumServerUnreachableFailure());
    } finally {
      socket?.destroy();
    }
  }

  static Future<Object?> _request(
    Socket socket,
    StreamIterator<String> responses,
    int id,
    String method,
    List<Object> params,
  ) async {
    socket.write(
      '${jsonEncode({'id': id, 'method': method, 'params': params})}\n',
    );
    if (await responses.moveNext()) {
      final response = jsonDecode(responses.current);
      if (response is Map &&
          response['id'] == id &&
          response['error'] == null &&
          response.containsKey('result')) {
        return response['result'];
      }
    }
    throw const FormatException('Invalid Electrum RPC response');
  }

  static Stream<String> _readFrames(Socket socket) async* {
    final frame = <int>[];
    await for (final chunk in socket) {
      for (final byte in chunk) {
        if (byte == 10) {
          yield utf8.decode(frame);
          frame.clear();
        } else {
          // A valid reply to these methods is only a few hundred bytes.
          if (frame.length == 8192) {
            throw const FormatException('Oversized Electrum RPC response');
          }
          frame.add(byte);
        }
      }
    }
  }

  static final _headerPattern = RegExp(r'^[0-9a-fA-F]{160}$');

  // Bitcoin Core chainparams: version, zero previous hash and genesis merkle
  // root are shared; each network has its own time, bits and nonce.
  static String? _genesisHeader(BitcoinNetwork network) {
    final tail = switch (network) {
      BitcoinNetwork.mainnet => '29ab5f49ffff001d1dac2b7c',
      // SHRINCSnet prototype runs on the signet genesis.
      BitcoinNetwork.testnet => '008f4d5fae77031e8ad22203',
      BitcoinNetwork.regtest => 'dae5494dffff7f2002000000',
      BitcoinNetwork.signet => null,
    };
    if (tail == null) return null;
    return '01000000'
        '0000000000000000000000000000000000000000000000000000000000000000'
        '3ba3edfd7a7b12b27ac72c3e67768f617fc81bc3888a51323a9fb8aa4b1e5e4a'
        '$tail';
  }
}

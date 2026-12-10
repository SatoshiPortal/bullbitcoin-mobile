import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:primitives/primitives.dart';
import 'package:sync/setup.dart';
import 'package:sync/sync.dart';

/// A TCP Electrum fixture with an empty history and a fixed Elements tip.
/// Each connection's first history request identifies a native scan; the
/// separate BDK preflight connection only pings.
final class LiquidElectrumFixture implements WalletConnectionPort {
  final ServerSocket _server;
  final _clients = <Socket, StreamSubscription<void>>{};
  final _pauses = <int, LiquidHistoryPause>{};
  final histories = <List<String>>[];
  late final StreamSubscription<Socket> _connections;
  bool _rejectHeader = false;

  LiquidElectrumFixture._(this._server) {
    _connections = _server.listen(_accept);
  }

  static Future<LiquidElectrumFixture> start() async => LiquidElectrumFixture._(
    await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
  );

  String get url => 'tcp://${_server.address.address}:${_server.port}';

  LiquidHistoryPause pauseScan(int scan) =>
      _pauses.putIfAbsent(scan, LiquidHistoryPause.new);

  /// Fail the next LWK connection after the separate BDK ping has succeeded.
  void returnMalformedHeaderOnce() => _rejectHeader = true;

  void resumeAll() {
    for (final pause in _pauses.values) {
      pause.resume();
    }
  }

  @override
  Future<Result<T, SyncFailure>> run<T>({
    required Network network,
    required Future<Result<T, SyncFailure>> Function(WalletConnection)
    operation,
    required bool Function(SyncFailure) mayRetry,
  }) => operation(
    WalletConnection(
      url: url,
      timeout: const Duration(seconds: 15),
      retry: 0,
      stopGap: 20,
      validateDomain: false,
    ),
  );

  void _accept(Socket socket) {
    List<String>? scan;
    final subscription = socket
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .asyncMap((line) async {
          final request = jsonDecode(line) as Map<String, Object?>;
          final method = request['method'];
          final Object? result;
          switch (method) {
            case 'server.version':
              result = ['fixture', '1.4'];
            case 'server.ping':
              result = null;
            case 'blockchain.headers.subscribe':
              // Elements static-proof header: version, prev hash, merkle
              // root, time, height and empty challenge/solution scripts.
              result = {
                'height': 1,
                'hex': _rejectHeader
                    ? '00'
                    : '01000000${'00' * 64}01000000010000000000',
              };
              _rejectHeader = false;
            case 'blockchain.scripthash.get_history':
              final params = request['params'] as List<Object?>;
              final hash = params.single as String;
              if (scan case final current?) {
                current.add(hash);
              } else {
                final current = scan = [hash];
                histories.add(current);
                final pause = _pauses[histories.length - 1];
                if (pause != null) await pause._hold();
              }
              result = <Object>[];
            default:
              throw StateError('Unexpected Liquid Electrum method: $method');
          }
          socket.writeln(
            jsonEncode({
              'jsonrpc': '2.0',
              'id': request['id'],
              'result': result,
            }),
          );
        })
        .listen((_) {});
    _clients[socket] = subscription;
  }

  Future<void> close() async {
    resumeAll();
    await _connections.cancel();
    await _server.close();
    for (final MapEntry(key: socket, value: subscription) in _clients.entries) {
      socket.destroy();
      await subscription.cancel();
    }
  }
}

final class LiquidHistoryPause {
  final _reached = Completer<void>();
  final _released = Completer<void>();

  /// Completes after the request is recorded but before any reply is sent.
  Future<void> get reached => _reached.future;

  Future<void> _hold() {
    _reached.complete();
    return _released.future;
  }

  void resume() {
    if (!_released.isCompleted) _released.complete();
  }
}

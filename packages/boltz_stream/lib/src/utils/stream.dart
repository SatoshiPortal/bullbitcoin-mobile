import 'dart:async';
import 'dart:convert';

import 'package:rust_bindings/boltz.dart';
import 'package:web_socket_channel/io.dart';

class BoltzWebSocket {
  IOWebSocketChannel? channel;
  StreamController<SwapStreamStatus>? _broadcastController;
  StreamSubscription? _channelSubscription;

  /// Interval for protocol-level WebSocket pings. When the peer stops
  /// answering (e.g. half-open connection after a mobile network change), the
  /// socket closes and [onDone] fires instead of hanging silently.
  final Duration pingInterval;

  /// Sent with the connection request, on every reconnect too.
  final Map<String, String>? headers;

  /// How long one connection attempt may take before it fails. Null picks
  /// [connectTimeoutFor] the server address.
  final Duration? connectTimeout;

  /// Called when the socket closes for any reason other than [dispose] or
  /// [reconnect]. Consumers should reconnect (with backoff) and re-subscribe
  /// their swap ids.
  void Function()? onDone;

  /// Called when the socket reports an error. The error is also forwarded to
  /// [stream] listeners.
  void Function(Object error)? onError;

  /// Called when a connection attempt, the first one or a [reconnect], is
  /// established.
  void Function()? onConnected;

  /// Called when a connection attempt, the first one or a [reconnect], fails
  /// before it is established.
  void Function(Object error)? onConnectFailed;

  String? _baseUrl;
  bool _disposed = false;

  BoltzWebSocket._({
    required this.pingInterval,
    this.headers,
    this.connectTimeout,
    this.onDone,
    this.onError,
    this.onConnected,
    this.onConnectFailed,
  });

  Stream<SwapStreamStatus> get stream => _broadcastController!.stream;

  static BoltzWebSocket create(
    String boltzUrl, {
    Map<String, String>? headers,
    Duration pingInterval = const Duration(seconds: 30),
    Duration? connectTimeout,
    void Function()? onDone,
    void Function(Object error)? onError,
    void Function()? onConnected,
    void Function(Object error)? onConnectFailed,
  }) {
    BoltzWebSocket stream = BoltzWebSocket._(
      headers: headers,
      pingInterval: pingInterval,
      connectTimeout: connectTimeout,
      onDone: onDone,
      onError: onError,
      onConnected: onConnected,
      onConnectFailed: onConnectFailed,
    );
    stream.initialize(boltzUrl);
    return stream;
  }

  void initialize(String baseUrl) {
    _baseUrl = baseUrl;
    _disposed = false;
    final url = wssProtocolCheck('$baseUrl/ws');
    final attempt = IOWebSocketChannel.connect(
      url,
      headers: headers,
      pingInterval: pingInterval,
      connectTimeout: connectTimeout ?? connectTimeoutFor(url),
    );
    channel = attempt;
    bool current() => !_disposed && identical(channel, attempt);
    unawaited(
      attempt.ready.then(
        (_) {
          if (current()) onConnected?.call();
        },
        onError: (Object error) {
          if (current()) onConnectFailed?.call(error);
        },
      ),
    );
    _broadcastController ??= StreamController<SwapStreamStatus>.broadcast();
    _channelSubscription = channel!.stream.listen(
      (msg) {
        final resp = jsonDecode(msg);
        if (resp['event'] == 'pong') {
          return;
        }
        if (resp['error'] != null) {
          _broadcastController!.add(
            SwapStreamStatus(
              id: '',
              status: SwapStatus.swapError,
              error: resp['error'],
            ),
          );
        } else if (resp['event'] == 'update') {
          final swapList = resp['args'];
          for (final swap in swapList) {
            if (swap['error'] == null) {
              _broadcastController!.add(
                SwapStreamStatus.fromJson(json: jsonEncode(swap)),
              );
            } else {
              _broadcastController!.add(
                SwapStreamStatus(
                  id: swap['id'],
                  status: SwapStatus.swapError,
                  error: swap['error'],
                ),
              );
            }
          }
        }
      },
      onError: (error) {
        _broadcastController!.addError(error);
        onError?.call(error);
      },
      onDone: () {
        if (!_disposed) {
          onDone?.call();
        }
      },
    );
  }

  /// Closes the current socket and connects again to the same URL, keeping
  /// [stream] (and its listeners) alive. Swap subscriptions are not restored;
  /// call [subscribe] again after reconnecting.
  void reconnect() {
    final baseUrl = _baseUrl;
    if (baseUrl == null) {
      return;
    }
    _channelSubscription?.cancel();
    channel?.sink.close();
    initialize(baseUrl);
  }

  /// Application-level ping; Boltz replies with `{"event": "pong"}`, which is
  /// consumed internally.
  void ping() {
    channel?.sink.add(jsonEncode({'op': 'ping'}));
  }

  void subscribe(List<String> swapIds) {
    Map<String, dynamic> payload = {
      'op': 'subscribe',
      'channel': 'swap.update',
      'args': swapIds,
    };
    channel!.sink.add(jsonEncode(payload));
  }

  void unsubscribe(List<String> swapIds) {
    Map<String, dynamic> payload = {
      'op': 'unsubscribe',
      'channel': 'swap.update',
      'args': swapIds,
    };
    channel!.sink.add(jsonEncode(payload));
  }

  void dispose() {
    _disposed = true;
    _channelSubscription?.cancel();
    _broadcastController?.close();
    channel?.sink.close();
  }
}

/// A blackholed network or a stalled route would otherwise hold a connection
/// attempt until the operating system gives up. An onion service needs a
/// circuit built first, so it gets longer.
Duration connectTimeoutFor(String url) {
  final host = Uri.tryParse(url)?.host ?? '';
  return host.endsWith('.onion')
      ? const Duration(seconds: 60)
      : const Duration(seconds: 20);
}

String wssProtocolCheck(String url) {
  const List<String> wsProtocols = ['wss://', 'ws://'];
  const List<String> httpProtocols = ['http://', 'https://'];
  for (var protocol in httpProtocols) {
    if (url.startsWith(protocol)) {
      url = url.substring(protocol.length);
      break;
    }
  }
  for (var protocol in wsProtocols) {
    if (url.startsWith(protocol)) {
      return url;
    }
  }
  return 'wss://$url';
}

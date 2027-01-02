import 'dart:async';

import 'package:bbx_api/bbx_api.dart';
import 'package:bull_logger/bull_logger.dart' show log;
import 'package:primitives/primitives.dart';

import '../domain/entities/notification_message.dart';
import '../domain/exchange_environment.dart';
import '../domain/exchange_failure.dart';
import 'bbx_api_notification_datasource.dart';

/// Primary/driving adapter that receives WebSocket notification events
/// and exposes them as a stream for the application to consume.
///
/// This service listens to WebSocket events from the exchange API and routes
/// them based on the current environment.
class ExchangeNotificationService {
  final Map<ExchangeEnvironment, BbxApiNotificationDatasource> _datasources;

  final _messageController =
      StreamController<
        Result<NotificationMessage, ExchangeFailure>
      >.broadcast();

  final _subscriptions =
      <StreamSubscription<Result<BbxNotification, BbxFailure>>>[];

  /// The environment of the socket the caller asked for; only [connect] and
  /// [disconnect] change it, never a read.
  ExchangeEnvironment? _connected;
  int _generation = 0;

  ExchangeNotificationService({
    required BbxApiNotificationDatasource mainnetDatasource,
    required BbxApiNotificationDatasource testnetDatasource,
    BbxApiNotificationDatasource? regtestDatasource,
  }) : _datasources = {
         ExchangeEnvironment.mainnet: mainnetDatasource,
         ExchangeEnvironment.testnet: testnetDatasource,
         ExchangeEnvironment.regtest: ?regtestDatasource,
       } {
    // Forward a socket's events only while it is the one asked for.
    for (final MapEntry(key: environment, value: datasource)
        in _datasources.entries) {
      _subscriptions.add(
        datasource.events.listen((event) {
          if (_connected == environment) _forward(event);
        }),
      );
    }
  }

  /// Forwards an owned message or a recoverable failure.
  ///
  /// The socket already bounds its connection-failure diagnostics, so only a
  /// malformed event is persisted here; connection retries stay console-only.
  /// Neither the frame nor the server's text is kept.
  void _forward(Result<BbxNotification, BbxFailure> event) {
    switch (event) {
      case Ok(:final value):
        _messageController.add(
          Ok(
            NotificationMessage(
              kind: _kind(value.kind),
              orderId: value.orderId,
              event: value.event,
            ),
          ),
        );
      case Err(:final failure):
        const message = 'WebSocket notification dropped';
        if (failure is BbxResponseFormatFailure) {
          log.fine(message, error: failure.runtimeType);
        } else {
          log.info(message, error: failure.runtimeType);
        }
        _messageController.add(
          const Err(ExchangeNotificationsUnavailableFailure()),
        );
    }
  }

  /// Maps the socket's owned kind to the app's, with an explicit case per
  /// value so a new kind has to be placed deliberately.
  static NotificationMessageKind _kind(BbxNotificationKind kind) =>
      switch (kind) {
        BbxNotificationKind.balance => NotificationMessageKind.balance,
        BbxNotificationKind.group => NotificationMessageKind.group,
        BbxNotificationKind.kyc => NotificationMessageKind.kyc,
        BbxNotificationKind.userPreferences =>
          NotificationMessageKind.userPreferences,
        BbxNotificationKind.message => NotificationMessageKind.message,
        BbxNotificationKind.order => NotificationMessageKind.order,
        BbxNotificationKind.limitOrder => NotificationMessageKind.limitOrder,
        BbxNotificationKind.user => NotificationMessageKind.user,
        BbxNotificationKind.recipient => NotificationMessageKind.recipient,
        BbxNotificationKind.unknown => NotificationMessageKind.unknown,
      };

  /// Connects the socket of [environment] (the session's) and closes the
  /// others, without holding the access queue during the handshake.
  Future<Result<void, ExchangeFailure>> connect(
    ExchangeEnvironment environment,
  ) async {
    final generation = ++_generation;
    _connected = environment;
    for (final MapEntry(:key, :value) in _datasources.entries) {
      if (key != environment) value.disconnect();
    }
    final datasource = _datasources[environment];
    if (datasource == null) {
      return const Err(ExchangeUnsupportedNetworkFailure());
    }
    final result = await datasource.connect();
    if (generation != _generation) {
      return const Err(ExchangeOperationStaleFailure());
    }
    return result.mapErr(
      (_) => const ExchangeNotificationsUnavailableFailure(),
    );
  }

  /// Disconnects every environment's socket.
  void disconnect() {
    _generation++;
    _connected = null;
    for (final datasource in _datasources.values) {
      datasource.disconnect();
    }
  }

  /// Single stream of notification messages from the active network
  Stream<Result<NotificationMessage, ExchangeFailure>> get messageStream =>
      _messageController.stream;

  bool get isConnected => _datasources[_connected]?.isConnected ?? false;

  /// Closes the sockets and opens the one of [environment] again, as after
  /// the platform dropped it.
  Future<Result<void, ExchangeFailure>> reconnect(
    ExchangeEnvironment environment,
  ) async {
    disconnect();
    final generation = _generation;
    await Future.delayed(const Duration(milliseconds: 500));
    if (generation != _generation) {
      return const Err(ExchangeOperationStaleFailure());
    }
    return connect(environment);
  }

  Future<void> dispose() async {
    disconnect();
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    for (final datasource in _datasources.values) {
      datasource.dispose();
    }
    await _messageController.close();
  }
}

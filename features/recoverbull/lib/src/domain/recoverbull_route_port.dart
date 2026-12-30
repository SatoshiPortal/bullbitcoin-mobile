import 'package:bull_tor/tor.dart';
import 'package:primitives/primitives.dart';

import 'recoverbull_failure.dart';

/// Selected by the settings owner, preserving external-proxy preference and
/// develop's circuit-isolated session lifetime. Never acquires a session in advance.
abstract interface class RecoverBullRoutePort {
  /// [viaSnowflake] restarts embedded Tor straight through Snowflake, when the
  /// user's mode lets the app choose its transport (see [snowflakeAvailable]).
  Future<Result<RecoverBullRoute, RecoverBullFailure>> open({
    bool restartEmbedded = false,
    bool viaSnowflake = false,
  });

  /// Whether the user's Tor settings let a flow restart through Snowflake.
  bool get snowflakeAvailable;

  /// Tor readiness for the connection screen: the current state, then changes.
  /// Observing never acquires a route.
  Stream<TorConnectionState> watch();
}

/// An engine-backed route can start embedded Tor without opening a session.
abstract interface class WarmableRecoverBullRoutePort
    implements RecoverBullRoutePort {
  Future<void> warmUp();
}

/// HTTP authentication of one key server, never sent to another.
final class RecoverBullAuthorization {
  final Uri server;

  /// The `Authorization` header value.
  final String header;

  const RecoverBullAuthorization({required this.server, required this.header});
}

final class RecoverBullRoute {
  final TorRoute route;
  final Future<void> Function() _release;
  Future<void>? _closing;

  /// Null for a server without HTTP authentication.
  final RecoverBullAuthorization? authorization;

  RecoverBullRoute(this.route, this._release, {this.authorization});

  Future<void> close() => _closing ??= _release();
}

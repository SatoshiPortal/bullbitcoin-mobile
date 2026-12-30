import 'package:swaps/swaps.dart'
    show SwapServerConnection, SwapServerConnectionEvent;

import 'home_warning_threshold.dart';

/// Home's swap server warning, decided from the live connection alone: the
/// connection opens only to follow a swap, and the warning needs
/// [homeWarningFailureThreshold] failures in a row. A connection counts as a
/// success only once it has stayed open for [heldAfter]; one that closes
/// sooner is a failure, so a server that accepts and drops the socket still
/// warns.
final class HomeSwapServerWarning {
  static const heldAfter = Duration(seconds: 10);

  int _failures = 0;
  DateTime? _connectedAt;

  /// Answers whether the decision changed at the time of [event].
  bool record(SwapServerConnectionEvent event) {
    final before = _tripped(event.at);
    _settle(event.at);
    switch (event.kind) {
      case SwapServerConnection.connectFailed:
        _failures++;
        _connectedAt = null;
      case SwapServerConnection.connected:
        _connectedAt = event.at;
      case SwapServerConnection.closed:
        if (_connectedAt != null) _failures++;
        _connectedAt = null;
      case SwapServerConnection.restarted:
        _failures = 0;
        _connectedAt = null;
    }
    return before != _tripped(event.at);
  }

  bool visible({required bool swapsInProgress, required DateTime now}) =>
      swapsInProgress && _tripped(now);

  /// When the open connection will count as held and clear the warning, or
  /// null when nothing is pending.
  DateTime? get clearsAt {
    final connectedAt = _connectedAt;
    if (connectedAt == null || _failures < homeWarningFailureThreshold) {
      return null;
    }
    return connectedAt.add(heldAfter);
  }

  void _settle(DateTime at) {
    if (_held(at)) {
      _failures = 0;
      _connectedAt = null;
    }
  }

  bool _held(DateTime at) {
    final connectedAt = _connectedAt;
    return connectedAt != null && at.difference(connectedAt) >= heldAfter;
  }

  bool _tripped(DateTime now) =>
      !_held(now) && _failures >= homeWarningFailureThreshold;
}

import 'package:swaps/swaps.dart' show SwapServerConnection;

import 'home_warning_threshold.dart';

/// Home's swap server warning, decided from the live connection alone: the
/// connection opens only to follow a swap, and the warning needs
/// [homeWarningFailureThreshold] failed connection attempts in a row.
final class HomeSwapServerWarning {
  int _failures = 0;

  /// Answers whether the decision changed.
  bool record(SwapServerConnection connection) {
    final before = _tripped;
    _failures = switch (connection) {
      SwapServerConnection.connectFailed => _failures + 1,
      SwapServerConnection.connected || SwapServerConnection.restarted => 0,
    };
    return before != _tripped;
  }

  bool visible({required bool swapsInProgress}) => swapsInProgress && _tripped;

  bool get _tripped => _failures >= homeWarningFailureThreshold;

  void reset() => _failures = 0;
}

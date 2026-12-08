import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

import '../domain/ports/network_presence_port.dart';

/// Tracks whether any network interface is up, through connectivity_plus.
///
/// Unknown until the first answer, and treated as absent meanwhile, so an
/// early "offline" verdict is never turned into a censorship claim.
final class ConnectivityNetworkPresence implements NetworkPresencePort {
  final Connectivity _connectivity;
  final StreamController<bool> _changes = StreamController<bool>.broadcast();
  StreamSubscription<List<ConnectivityResult>>? _subscription;
  bool _hasNetwork = false;

  ConnectivityNetworkPresence({Connectivity? connectivity})
    : _connectivity = connectivity ?? Connectivity() {
    _subscription = _connectivity.onConnectivityChanged.listen(
      _update,
      onError: (Object _) {},
    );
    unawaited(
      _connectivity.checkConnectivity().then(_update, onError: (Object _) {}),
    );
  }

  @override
  bool get hasNetwork => _hasNetwork;

  @override
  Stream<bool> get changes => _changes.stream;

  void _update(List<ConnectivityResult> results) {
    final hasNetwork = results.any(
      (result) => result != ConnectivityResult.none,
    );
    if (hasNetwork == _hasNetwork) return;
    _hasNetwork = hasNetwork;
    if (!_changes.isClosed) _changes.add(hasNetwork);
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    await _changes.close();
  }
}

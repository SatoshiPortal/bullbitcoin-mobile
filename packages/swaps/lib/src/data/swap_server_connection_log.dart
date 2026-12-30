import 'dart:async';

import 'package:swaps/src/domain/entities/swap_server_connection.dart';

/// Broadcasts connection events and replays the current sequence to every new
/// listener, so a listener that joins while the connection is in backoff sees
/// the failures that led there.
final class SwapServerConnectionLog {
  static const _kept = 8;

  final StreamController<SwapServerConnectionEvent> _events =
      StreamController<SwapServerConnectionEvent>.broadcast();
  final List<SwapServerConnectionEvent> _recent = [];

  Stream<SwapServerConnectionEvent> get stream =>
      Stream<SwapServerConnectionEvent>.multi((listener) {
        _recent.forEach(listener.add);
        final subscription = _events.stream.listen(
          listener.add,
          onDone: listener.close,
        );
        listener.onCancel = subscription.cancel;
      });

  void add(SwapServerConnectionEvent event) {
    if (_events.isClosed) return;
    if (event.kind == SwapServerConnection.restarted) _recent.clear();
    _recent.add(event);
    if (_recent.length > _kept) _recent.removeAt(0);
    _events.add(event);
  }

  Future<void> close() => _events.close();
}

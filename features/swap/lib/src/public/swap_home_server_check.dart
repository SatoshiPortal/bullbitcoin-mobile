import 'package:swaps/swaps.dart' show BoltzSwaps, SwapServerConnectionEvent;

import '../domain/usecases/watch_swap_server_connection_usecase.dart';

/// The swap server's live-connection attempts and closes for the Home
/// warning, replayed for the current sequence to a new listener, without
/// details about configured credentials or the transport failure.
abstract interface class SwapHomeServerCheck {
  factory SwapHomeServerCheck(BoltzSwaps boltz) = _SwapHomeServerCheck;

  Stream<SwapServerConnectionEvent> connection();
}

final class _SwapHomeServerCheck implements SwapHomeServerCheck {
  final WatchSwapServerConnectionUsecase _watch;

  _SwapHomeServerCheck(BoltzSwaps boltz)
    : _watch = WatchSwapServerConnectionUsecase(boltz);

  @override
  Stream<SwapServerConnectionEvent> connection() => _watch.execute();
}

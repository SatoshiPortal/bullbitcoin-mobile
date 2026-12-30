import 'package:swaps/swaps.dart' show BoltzSwaps, SwapServerConnection;

import '../domain/usecases/watch_swap_server_connection_usecase.dart';

/// The swap server's live-connection attempts for the Home warning, without
/// details about configured credentials or the transport failure.
abstract interface class SwapHomeServerCheck {
  factory SwapHomeServerCheck(BoltzSwaps boltz) = _SwapHomeServerCheck;

  Stream<SwapServerConnection> connection();
}

final class _SwapHomeServerCheck implements SwapHomeServerCheck {
  final WatchSwapServerConnectionUsecase _watch;

  _SwapHomeServerCheck(BoltzSwaps boltz)
    : _watch = WatchSwapServerConnectionUsecase(boltz);

  @override
  Stream<SwapServerConnection> connection() => _watch.execute();
}

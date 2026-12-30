import 'package:swaps/swaps.dart' show BoltzSwaps, SwapServerConnectionEvent;

class WatchSwapServerConnectionUsecase {
  final BoltzSwaps _boltz;

  const WatchSwapServerConnectionUsecase(this._boltz);

  Stream<SwapServerConnectionEvent> execute() => _boltz.serverConnection;
}

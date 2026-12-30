import 'package:swaps/swaps.dart' show BoltzSwaps, SwapServerConnection;

class WatchSwapServerConnectionUsecase {
  final BoltzSwaps _boltz;

  const WatchSwapServerConnectionUsecase(this._boltz);

  Stream<SwapServerConnection> execute() => _boltz.serverConnection;
}

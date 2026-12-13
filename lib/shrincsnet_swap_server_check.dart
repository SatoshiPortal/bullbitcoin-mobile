import 'package:preferences/preferences.dart' show ActiveEnvironmentReader;
import 'package:primitives/primitives.dart' show BitcoinNetwork, Ok;
import 'package:swap_feature/swap_feature.dart' show SwapHomeServerCheck;

/// Skips the Boltz reachability check on testnet because Boltz has no SHRINCSnet server.
final class ShrincsnetSwapServerCheck implements SwapHomeServerCheck {
  final SwapHomeServerCheck _inner;
  final ActiveEnvironmentReader _environment;

  ShrincsnetSwapServerCheck(this._inner, this._environment);

  @override
  Future<bool> reachable() async {
    if (await _environment.readActiveEnvironment() case Ok(:final value)
        when value.bitcoinNetwork == BitcoinNetwork.testnet) {
      return true;
    }
    return _inner.reachable();
  }
}

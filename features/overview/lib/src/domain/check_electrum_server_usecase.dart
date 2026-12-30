import 'package:electrum/electrum.dart'
    show ElectrumFailure, ElectrumServerNetwork, ElectrumServerStatus;
import 'package:primitives/primitives.dart' show LiquidNetwork, Ok, Result;
import 'package:sync/sync.dart' show WalletKey;

typedef ElectrumServerCheck =
    Future<Result<ElectrumServerStatus, ElectrumFailure>> Function({
      required ElectrumServerNetwork network,
    });

/// Asks whether the servers a wallet syncs through answer, with the servers,
/// fallback rules and route the sync itself uses.
class CheckElectrumServerUsecase {
  final ElectrumServerCheck _check;

  const CheckElectrumServerUsecase(this._check);

  /// False for anything but a server that answered.
  Future<bool> execute(WalletKey key) async {
    final ElectrumServerNetwork network;
    try {
      network = ElectrumServerNetwork.fromNetworkEnv(
        key.network.env,
        isLiquid: key.network is LiquidNetwork,
      );
    } on Exception {
      return false;
    }
    return switch (await _check(network: network)) {
      Ok(value: ElectrumServerStatus.online) => true,
      _ => false,
    };
  }
}

import 'package:mempool/mempool.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';

/// Resolves the selected chain onto the active environment, once, at the
/// Preferences edge.
///
/// A mainnet [network] contributes its chain only: the active [Environment] is
/// the sole authority on mainnet, testnet, signet or regtest, so a chain marker
/// can never imply an environment by itself. A selection that already names a
/// concrete test environment must match the active one; a signet or regtest
/// selection is refused instead of being reattributed to mainnet or testnet.
/// Every unsupported environment is rejected before any operation runs.
Future<Result<T, MempoolFailure>> withMempoolSettingsNetwork<T>(
  Result<Environment, PreferencesFailure> environment, {
  required Network network,
  required Future<Result<T, MempoolFailure>> Function(Network) operation,
}) async {
  switch (environment) {
    case Err(:final failure):
      return Err(MempoolUnexpectedFailure(failure.logMessage));
    case Ok(:final value):
      // The selection must itself be a network whose server is a choice. Only mainnet
      // and testnet are; a signet or regtest selection is never reinterpreted
      // onto the active environment.
      if (!NetworkCapabilities.supports(
        network,
        NetworkCapability.publicFeeEstimates,
      )) {
        return Err(MempoolUnsupportedNetworkFailure(network));
      }
      final Network? resolved = switch (network) {
        BitcoinNetwork _ => BitcoinNetwork.tryFromName(value.name),
        LiquidNetwork _ => LiquidNetwork.tryFromName(value.name),
      };
      if (resolved == null) {
        return Err(MempoolUnsupportedNetworkFailure(network));
      }
      // A mainnet selection is a chain marker, but a selection carrying a
      // concrete test environment is already a network. Refuse a mismatch
      // instead of silently serving the active environment under that name.
      final selectionNamesAnotherEnvironment =
          network.env != NetworkEnv.mainnet && network != resolved;
      if (selectionNamesAnotherEnvironment ||
          !NetworkCapabilities.supports(
            resolved,
            NetworkCapability.publicFeeEstimates,
          )) {
        return Err(
          MempoolUnsupportedNetworkFailure(
            selectionNamesAnotherEnvironment ? network : resolved,
          ),
        );
      }
      return operation(resolved);
  }
}

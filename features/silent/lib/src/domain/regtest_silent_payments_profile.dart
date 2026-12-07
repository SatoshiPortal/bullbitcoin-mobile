import 'package:primitives/primitives.dart';

/// Default Silent Payments backends for the build-selected local regtest stack.
///
/// A local stack serves its Blindbit index and plaintext Electrum on fixed
/// ports of the host `BULL_REGTEST_HOST` names. A profile without a host does
/// not provide Blindbit; this feature keeps resolving its defaults at runtime.
final class RegtestSilentPaymentsProfile {
  /// Blindbit BIP352 index, as an `http://host:port` URL.
  final String blindbitUrl;

  /// The bwk Electrum backend, as a `tcp://host:port` URL.
  final String electrumUrl;

  const RegtestSilentPaymentsProfile._({
    required this.blindbitUrl,
    required this.electrumUrl,
  });

  /// The defaults for a regtest profile with a local fixture host.
  static RegtestSilentPaymentsProfile? forNetwork(
    NetworkEnv environment, {
    RegtestProfile? Function()? resolveProfile,
  }) {
    if (environment != NetworkEnv.regtest) return null;
    try {
      final profile =
          (resolveProfile ?? () => RegtestProfile.forNetwork(environment))();
      if (profile case RegtestProfile(host: final host?)) {
        return RegtestSilentPaymentsProfile._(
          blindbitUrl: Uri(scheme: 'http', host: host, port: 8000).toString(),
          electrumUrl: profile.electrumBitcoin.toString(),
        );
      }
      return null;
    } on ArgumentError {
      // An invalid stack selection leaves the existing runtime fallback intact.
      return null;
    }
  }

  /// [forNetwork] at the regtest environment of this build.
  static RegtestSilentPaymentsProfile? fromBuildEnvironment() =>
      forNetwork(NetworkEnv.regtest);
}

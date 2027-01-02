import 'package:primitives/primitives.dart';

/// Default Silent Payments backends for the regtest of this build.
///
/// A profile without Blindbit leaves this feature resolving its defaults at
/// runtime.
final class RegtestSilentPaymentsProfile {
  /// Blindbit BIP352 index URL.
  final String blindbitUrl;

  /// The bwk Electrum backend, as a `tcp` or `ssl` URL with a port.
  final String electrumUrl;

  const RegtestSilentPaymentsProfile._({
    required this.blindbitUrl,
    required this.electrumUrl,
  });

  /// The defaults for a regtest profile with a Blindbit index.
  static RegtestSilentPaymentsProfile? forNetwork(
    NetworkEnv environment, {
    RegtestProfile? Function()? resolveProfile,
  }) {
    if (environment != NetworkEnv.regtest) return null;
    try {
      final profile =
          (resolveProfile ?? () => RegtestProfile.forNetwork(environment))();
      if (profile case RegtestProfile(blindbit: final blindbit?)) {
        return RegtestSilentPaymentsProfile._(
          blindbitUrl: blindbit.toString(),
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

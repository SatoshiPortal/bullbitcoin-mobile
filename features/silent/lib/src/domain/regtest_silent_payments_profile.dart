import 'package:primitives/primitives.dart';

/// Default Silent Payments backends for the build-selected local regtest stack.
///
/// A local stack serves its Blindbit index and plaintext Electrum on fixed
/// ports of the host `BULL_REGTEST_HOST` names, so one define configures the
/// whole feature. The hosted stack publishes no Blindbit server, which is why
/// it is not modelled here and keeps resolving its defaults at runtime.
///
/// Both ports are literals on purpose, like the wallet's other local regtest
/// profiles: port 50000 matches `RegtestElectrumProfile` in `package:electrum`,
/// and this feature does not depend on that package just to share a constant.
final class RegtestSilentPaymentsProfile {
  /// Blindbit BIP352 index, as an `http://host:port` URL.
  final String blindbitUrl;

  /// The bwk Electrum backend, as a `tcp://host:port` URL.
  final String electrumUrl;

  const RegtestSilentPaymentsProfile._({
    required this.blindbitUrl,
    required this.electrumUrl,
  });

  /// The profile of the local stack this build selects, or null when it has
  /// none: another environment, no define, malformed define, or the hosted
  /// stack.
  static RegtestSilentPaymentsProfile? forNetwork(
    NetworkEnv environment, {
    String host = const String.fromEnvironment('BULL_REGTEST_HOST'),
    RegtestHostedDefines hosted = const RegtestHostedDefines(),
  }) {
    try {
      final profile = RegtestHostProfile.forNetwork(
        environment,
        host: host,
        hosted: hosted,
      );
      if (profile is! LocalRegtestHost) return null;
      return RegtestSilentPaymentsProfile._(
        blindbitUrl: Uri(
          scheme: 'http',
          host: profile.host,
          port: 8000,
        ).toString(),
        electrumUrl: Uri(
          scheme: 'tcp',
          host: profile.host,
          port: 50000,
        ).toString(),
      );
    } on ArgumentError {
      // An invalid stack selection leaves the existing runtime fallback intact.
      return null;
    }
  }

  /// [forNetwork] at the regtest environment of this build.
  static RegtestSilentPaymentsProfile? fromBuildEnvironment() =>
      forNetwork(NetworkEnv.regtest);
}

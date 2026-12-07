import 'package:primitives/primitives.dart';

/// Regtest Electrum endpoints, consumed only after regtest authorization.
///
/// Both provisioning and managed-default restoration use these same strings.
final class RegtestElectrumProfile {
  final String bitcoin;
  final String liquid;

  const RegtestElectrumProfile._({required this.bitcoin, required this.liquid});

  /// The local stack at [host].
  factory RegtestElectrumProfile({required String host}) {
    try {
      return RegtestElectrumProfile.of(
        RegtestProfile.forRegtest(host: host, defines: const {}),
      );
    } on ArgumentError {
      // The provisioning boundary models invalid configuration as a failure.
      throw const FormatException('Invalid regtest Electrum host');
    }
  }

  factory RegtestElectrumProfile.of(RegtestProfile profile) =>
      RegtestElectrumProfile._(
        bitcoin: profile.electrumBitcoin.toString(),
        liquid: profile.electrumLiquid.toString(),
      );

  factory RegtestElectrumProfile.fromBuildEnvironment() {
    try {
      return RegtestElectrumProfile.of(RegtestProfile.forRegtest());
    } on ArgumentError {
      // The provisioning boundary models invalid configuration as a failure.
      throw const FormatException('Invalid regtest Electrum configuration');
    }
  }

  String endpoint({required bool isLiquid}) => isLiquid ? liquid : bitcoin;
}

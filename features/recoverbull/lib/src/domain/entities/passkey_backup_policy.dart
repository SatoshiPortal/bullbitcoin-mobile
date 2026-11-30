import 'package:primitives/primitives.dart';

/// The single build-pinned policy that unlocks passkey-protected backups.
///
/// There is no runtime relying-party selection and no fallback: every ceremony
/// uses [relyingPartyId], and the feature exists only in a debug Android build
/// running on regtest. Release builds, other platforms and every other network
/// stay on the version 1 password flow.
final class PasskeyBackupPolicy {
  /// The only accepted relying-party ID, already in canonical form.
  static const relyingPartyId = 'passkey-demo.ethicnology.com';

  final bool debug;
  final bool android;
  final BitcoinNetwork network;

  const PasskeyBackupPolicy({
    required this.debug,
    required this.android,
    required this.network,
  });

  bool get isAvailable => debug && android && network == BitcoinNetwork.regtest;
}

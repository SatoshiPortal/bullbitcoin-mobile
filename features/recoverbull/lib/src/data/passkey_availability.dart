import 'package:primitives/primitives.dart';

/// The relying party comes from the build, never from a vault or a server.
///
/// Empty by default: an ordinary build does not advertise passkeys at all.
const recoverBullPasskeyRpId = String.fromEnvironment(
  'RECOVERBULL_PASSKEY_RP_ID',
);

/// Restricts the experimental passkey integration to explicitly configured
/// Android debug builds on Regtest.
bool passkeysAvailableForBuild({
  required bool debug,
  required bool android,
  required bool web,
  required String rpId,
  required BitcoinNetwork? network,
}) {
  if (!debug || !android || web || rpId.isEmpty) return false;
  return network == BitcoinNetwork.regtest;
}

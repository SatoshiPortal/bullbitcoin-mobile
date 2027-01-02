import 'package:primitives/primitives.dart';

/// Paste classifier only. Bech32m policy-version checksum + main/test HRP.
/// Testnet, signet and regtest share tark: only native quote can distinguish
/// the account's server/network and validate the policy and delivery payload.
bool isArkAddress(String input, {required BitcoinNetwork network}) {
  if (input.length > 4096) return false;
  return switch (decodeBech32m(input)) {
    (final prefix, [1, _, ...]) =>
      prefix == (network == BitcoinNetwork.mainnet ? 'ark' : 'tark'),
    _ => false,
  };
}

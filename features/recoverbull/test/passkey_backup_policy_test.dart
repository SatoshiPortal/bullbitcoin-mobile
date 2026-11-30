import 'package:bull_recoverbull/src/domain/entities/passkey_backup_policy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart' show BitcoinNetwork;
import 'package:recoverbull/recoverbull.dart' show canonicalRpId;

void main() {
  test('the relying party is the pinned canonical debug domain', () {
    expect(PasskeyBackupPolicy.relyingPartyId, 'passkey-demo.ethicnology.com');
    expect(canonicalRpId(PasskeyBackupPolicy.relyingPartyId), isNotEmpty);
    expect(
      canonicalRpId(PasskeyBackupPolicy.relyingPartyId),
      PasskeyBackupPolicy.relyingPartyId,
    );
  });

  test('only debug Android builds on regtest unlock passkeys', () {
    for (final debug in [true, false]) {
      for (final android in [true, false]) {
        for (final network in BitcoinNetwork.values) {
          final policy = PasskeyBackupPolicy(
            debug: debug,
            android: android,
            network: network,
          );

          expect(
            policy.isAvailable,
            debug && android && network == BitcoinNetwork.regtest,
            reason: 'debug=$debug android=$android network=$network',
          );
        }
      }
    }
  });

  test('a release build on regtest stays disabled', () {
    expect(
      const PasskeyBackupPolicy(
        debug: false,
        android: true,
        network: BitcoinNetwork.regtest,
      ).isAvailable,
      isFalse,
    );
  });

  test('a debug Android build on any other network stays disabled', () {
    for (final network in [
      BitcoinNetwork.mainnet,
      BitcoinNetwork.testnet,
      BitcoinNetwork.signet,
    ]) {
      expect(
        PasskeyBackupPolicy(
          debug: true,
          android: true,
          network: network,
        ).isAvailable,
        isFalse,
        reason: '$network',
      );
    }
  });
}

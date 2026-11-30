import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import '../entities/passkey_ceremony.dart';
import '../recoverbull_failure.dart';

/// The platform WebAuthn ceremonies, behind a boundary the feature owns.
///
/// Implementations only transport the given bytes; every binding check happens
/// in the domain operation that calls this port, so a fake can prove where a
/// mismatch stops. Nothing here derives keys or talks to the network.
abstract interface class PasskeyAuthenticatorPort {
  /// Creates the passkey for [backupId] under the pinned relying party and
  /// returns its raw credential ID and the direct first PRF output.
  @useResult
  Future<Result<PasskeyRegistration, RecoverBullFailure>> register({
    required String rpId,
    required List<int> challenge,
    required List<int> backupId,
    required List<int> prfSalt,
  });

  /// Asserts the persisted [credentialId] for [backupId] and returns the
  /// returned raw credential, user handle and direct first PRF output.
  @useResult
  Future<Result<PasskeyAssertion, RecoverBullFailure>> assertPasskey({
    required String rpId,
    required List<int> challenge,
    required List<int> backupId,
    required List<int> credentialId,
    required List<int> prfSalt,
  });
}

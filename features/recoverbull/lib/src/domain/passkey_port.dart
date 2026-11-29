import 'dart:typed_data';

import 'package:primitives/primitives.dart';

import 'entities/vault_passkey.dart';
import 'recoverbull_failure.dart';

/// The platform passkey ceremonies, restricted to the relying party this build
/// is configured with.
///
/// Registration returns both the public metadata the vault keeps and the PRF
/// output the caller owns and must erase. Authentication returns only the PRF.
abstract interface class PasskeyPort {
  /// The only relying party this build may register or authenticate with.
  String get rpId;

  /// Creates a discoverable credential for [userId] and evaluates a fresh
  /// random salt with it. Fails before returning anything when the platform
  /// does not deliver a usable PRF result.
  Future<Result<({VaultPasskey passkey, Uint8List prf}), RecoverBullFailure>>
  register({required String userId});

  /// Evaluates the stored salt with the exact stored credential.
  Future<Result<Uint8List, RecoverBullFailure>> authenticate(
    VaultPasskey passkey,
  );
}

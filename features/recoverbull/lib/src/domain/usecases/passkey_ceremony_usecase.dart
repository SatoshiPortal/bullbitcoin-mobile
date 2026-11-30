import 'dart:math';

import 'package:convert/convert.dart' as convert;
import 'package:primitives/primitives.dart';
import 'package:recoverbull/recoverbull.dart'
    show PasskeyDerivation, RecoverBullException;

import '../entities/encrypted_vault.dart';
import '../entities/passkey_backup_policy.dart';
import '../entities/passkey_ceremony.dart';
import '../entities/passkey_server_keys.dart';
import '../entities/vault_passkey.dart';
import '../recoverbull_failure.dart';
import '../repositories/passkey_authenticator_port.dart';

/// Turns a passkey ceremony into the transient server keys of a version 2
/// vault, after every binding check succeeds.
///
/// The PRF output only protects the key-server envelope. The vault key and the
/// file format stay exactly as the previous phases defined them, and this
/// operation never reaches the network: it either returns typed keys or one
/// typed failure.
final class PasskeyCeremonyUsecase {
  static const _challengeBytes = 32;

  final PasskeyBackupPolicy _policy;
  final PasskeyAuthenticatorPort _authenticator;
  final Random _random;

  PasskeyCeremonyUsecase(this._policy, this._authenticator, {Random? random})
    : _random = random ?? Random.secure();

  /// Registers the passkey whose `user.id` is exactly [backupId], then derives
  /// the server keys. The returned passkey carries the raw credential bytes
  /// that must be persisted with the vault; no PRF output is persisted.
  Future<Result<PasskeyBackupRegistration, RecoverBullFailure>> register({
    required List<int> backupId,
  }) async {
    if (!_policy.isAvailable) {
      return const Err(VaultPasskeyUnavailableFailure());
    }
    if (backupId.length != PasskeyDerivation.keyLength) {
      return const Err(VaultPasskeyUnavailableFailure());
    }
    final id = List<int>.of(backupId);
    final Result<PasskeyRegistration, RecoverBullFailure> ceremony;
    try {
      ceremony = await _authenticator.register(
        rpId: PasskeyBackupPolicy.relyingPartyId,
        challenge: _challenge(),
        backupId: List<int>.of(id),
        prfSalt: PasskeyDerivation.prfSalt(backupId: id),
      );
    } on RecoverBullException {
      return const Err(VaultPasskeyUnavailableFailure());
    }
    switch (ceremony) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        try {
          final passkey = VaultPasskey(
            rpId: PasskeyBackupPolicy.relyingPartyId,
            credentialId: value.credentialId,
          );
          final keys = _deriveKeys(
            prfOutput: value.prfOutput,
            credentialId: value.credentialId,
            backupId: id,
          );
          return switch (keys) {
            Ok(:final value) => Ok(
              PasskeyBackupRegistration(passkey: passkey, keys: value),
            ),
            Err(:final failure) => Err(failure),
          };
        } on ArgumentError {
          return const Err(VaultPasskeyUnavailableFailure());
        } finally {
          _wipe(value.prfOutput);
        }
    }
  }

  /// Asserts the passkey recorded in [vault] and derives the server keys.
  ///
  /// The vault must be a version 2 vault whose canonical relying-party ID is
  /// the pinned one; any other vault is refused before the authenticator is
  /// invoked. The returned credential and user handle must match the persisted
  /// bytes exactly, and only then is the PRF output derived.
  Future<Result<PasskeyServerKeys, RecoverBullFailure>> restore({
    required EncryptedVault vault,
  }) async {
    if (!_policy.isAvailable) {
      return const Err(VaultPasskeyUnavailableFailure());
    }
    final passkey = vault.passkey;
    if (passkey == null) {
      return const Err(VaultPasskeyUnavailableFailure());
    }
    if (passkey.rpId != PasskeyBackupPolicy.relyingPartyId) {
      return const Err(VaultPasskeyUnavailableFailure());
    }
    final List<int> backupId;
    try {
      backupId = convert.hex.decode(vault.id);
    } on FormatException {
      return const Err(VaultPasskeyUnavailableFailure());
    }
    final Result<PasskeyAssertion, RecoverBullFailure> ceremony;
    try {
      ceremony = await _authenticator.assertPasskey(
        rpId: PasskeyBackupPolicy.relyingPartyId,
        challenge: _challenge(),
        backupId: List<int>.of(backupId),
        credentialId: List<int>.of(passkey.credentialId),
        prfSalt: PasskeyDerivation.prfSalt(backupId: backupId),
      );
    } on RecoverBullException {
      return const Err(VaultPasskeyUnavailableFailure());
    }
    switch (ceremony) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        try {
          if (!_sameBytes(value.credentialId, passkey.credentialId) ||
              !_sameBytes(value.userHandle, backupId)) {
            return const Err(VaultPasskeyUnavailableFailure());
          }
          return _deriveKeys(
            prfOutput: value.prfOutput,
            credentialId: passkey.credentialId,
            backupId: backupId,
          );
        } finally {
          _wipe(value.prfOutput);
        }
    }
  }

  List<int> _challenge() =>
      List<int>.generate(_challengeBytes, (_) => _random.nextInt(256));

  Result<PasskeyServerKeys, RecoverBullFailure> _deriveKeys({
    required List<int> prfOutput,
    required List<int> credentialId,
    required List<int> backupId,
  }) {
    try {
      final keys = PasskeyDerivation.deriveKeys(
        prfOutput: prfOutput,
        rpId: PasskeyBackupPolicy.relyingPartyId,
        credentialId: credentialId,
        backupId: backupId,
      );
      return Ok(
        PasskeyServerKeys(
          authenticationKey: keys.authenticationKey,
          encryptionKey: keys.encryptionKey,
        ),
      );
    } on RecoverBullException {
      return const Err(VaultPasskeyUnavailableFailure());
    } on ArgumentError {
      return const Err(VaultPasskeyUnavailableFailure());
    }
  }

  static bool _sameBytes(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Best effort on caller-owned mutable bytes. Plugin values are immutable
  /// strings and are never touched; an unmodifiable list is simply left alone.
  static void _wipe(List<int> bytes) {
    try {
      bytes.fillRange(0, bytes.length, 0);
    } on UnsupportedError {
      // Ownership of these bytes is not ours; nothing more can be done.
    }
  }
}

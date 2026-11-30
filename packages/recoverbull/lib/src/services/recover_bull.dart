import 'package:recoverbull/recoverbull.dart';
import 'package:recoverbull/src/services/encryption.dart';
import 'package:recoverbull/src/services/envelope_v2.dart';

/// RecoverBull helps you to create and restore bull backups
class RecoverBull {
  /// Creates an encrypted backup of your [secret] content
  /// using a provided [backupKey] for the encryption
  ///
  /// Parameters:
  /// - `secret` - The bytes of your plaintext to encrypt
  /// - `backupKey` - The bytes of the encryption key
  static BullBackup createBackup({
    required List<int> secret,
    required List<int> backupKey,
    DateTime? createdAt,
  }) {
    createdAt ??= DateTime.now().toUtc();

    try {
      if (secret.isEmpty) {
        throw RecoverBullException('Backup data cannot be empty');
      }

      if (secret.length > BullBackup.maxPlaintextBytes) {
        throw RecoverBullException(
          'Backup data exceeds ${BullBackup.maxPlaintextBytes} bytes',
        );
      }

      if (backupKey.length < 32) {
        throw RecoverBullException('32 bytes expected for the backup key');
      }

      final encryption = EncryptionService.encrypt(
        key: backupKey,
        plaintext: secret,
      );

      final encryptionEncoded = EncryptionService.mergeBytes(encryption);

      // Create and encode backup
      final backup = BullBackup(
        id: generateRandomBytes(length: 32),
        createdAt: createdAt.millisecondsSinceEpoch,
        ciphertext: encryptionEncoded,
        salt: generateRandomBytes(length: 16),
      );

      return backup;
    } catch (e) {
      if (e is RecoverBullException) rethrow;
      throw RecoverBullException('Failed to create backup: ${e.toString()}');
    }
  }

  /// Creates a version 2 passkey backup of [secret] using [backupKey].
  ///
  /// The caller supplies [backupId] so the same 32-byte id is used for the
  /// PRF salt, the platform passkey's `userHandle`, the sealed file and the
  /// key-server row. [rpId] and [credentialId] are the passkey metadata; the
  /// credential id is raw bytes and is encoded canonically in JSON.
  ///
  /// The file is sealed with AES-256-GCM under a key derived from
  /// [backupKey] and the raw [backupId] (see [V2Envelope.deriveFileKey]); the
  /// vault key itself never encrypts the file. The nonce is fresh random bytes
  /// for every call.
  ///
  /// Parameters:
  /// - `backupId` - The raw 32-byte backup identifier, chosen before passkey
  ///   registration
  /// - `rpId` - The relying-party domain of the passkey
  /// - `credentialId` - The raw WebAuthn credential id, 1..1023 bytes
  /// - `secret` - The bytes of your plaintext to encrypt
  /// - `backupKey` - The 32-byte vault key that encrypts the backup
  /// - `path` - Optional BIP85 derivation path of the backup key
  /// - `createdAt` - Creation time, in milliseconds since the Unix epoch
  static PasskeyBackup createPasskeyBackup({
    required List<int> backupId,
    required String rpId,
    required List<int> credentialId,
    required List<int> secret,
    required List<int> backupKey,
    String? path,
    DateTime? createdAt,
  }) {
    createdAt ??= DateTime.now().toUtc();

    try {
      if (backupId.length != V2Envelope.backupIdLength) {
        throw RecoverBullException('32 bytes expected for the backup id');
      }

      if (secret.isEmpty) {
        throw RecoverBullException('Backup data cannot be empty');
      }

      if (secret.length > PasskeyBackup.maxPlaintextBytes) {
        throw RecoverBullException(
          'Backup data exceeds ${PasskeyBackup.maxPlaintextBytes} bytes',
        );
      }

      if (backupKey.length != V2Envelope.keyLength) {
        throw RecoverBullException('32 bytes expected for the backup key');
      }

      final fileKey = V2Envelope.deriveFileKey(
        vaultKey: backupKey,
        backupId: backupId,
      );
      try {
        final ciphertext = V2Envelope.seal(
          key: fileKey,
          plaintext: secret,
          aad: V2Envelope.fileAad(backupId),
        );

        return PasskeyBackup(
          createdAt: createdAt.millisecondsSinceEpoch,
          id: backupId,
          ciphertext: ciphertext,
          path: path,
          rpId: rpId,
          credentialId: credentialId,
        );
      } finally {
        // The derived file key is ours alone: wipe it once the envelope
        // exists. The caller's vault key and secret are left untouched.
        fileKey.fillRange(0, fileKey.length, 0);
      }
    } catch (e) {
      if (e is RecoverBullException) rethrow;
      throw RecoverBullException(
        'Failed to create passkey backup: ${e.toString()}',
      );
    }
  }

  /// Restores data from an encrypted backup using a provided backup key.
  ///
  /// Accepts either container format, each with its own construction and no
  /// algorithm negotiation or fallback: version 1 ([BullBackup]) is
  /// AES-CBC/PKCS7 with an HMAC under the backup key itself, while version 2
  /// ([PasskeyBackup]) is AES-256-GCM under a key derived from the backup key
  /// and the container's raw id.
  ///
  /// A version 2 container authenticates before anything is returned: a
  /// tampered envelope fails and yields no plaintext.
  ///
  /// Parameters:
  /// - `backup` the encrypted backup container
  /// - `backupkey` encryption key to decrypt the backup
  static List<int> restoreBackup({
    required BackupContainer backup,
    required List<int> backupKey,
  }) {
    if (backup is PasskeyBackup) {
      return _restorePasskeyBackup(backup: backup, backupKey: backupKey);
    }

    try {
      Encryption encryption;
      try {
        final ciphertextBytes = backup.ciphertext;
        encryption = EncryptionService.splitBytes(ciphertextBytes);
      } catch (e) {
        throw RecoverBullException(
          'Invalid encrypted data format: ${e.toString()}',
        );
      }

      try {
        final plaintextBytes = EncryptionService.decrypt(
          ciphertext: encryption.ciphertext,
          nonce: encryption.nonce,
          key: backupKey,
          hmac: encryption.hmac,
        );

        return plaintextBytes;
      } catch (e) {
        throw RecoverBullException('Data is not valid UTF-8: ${e.toString()}');
      }
    } catch (e) {
      if (e is RecoverBullException) rethrow;
      throw RecoverBullException('Failed to restore backup: ${e.toString()}');
    }
  }

  /// Opens a version 2 file envelope with the key derived from [backupKey] and
  /// the container's raw id.
  static List<int> _restorePasskeyBackup({
    required PasskeyBackup backup,
    required List<int> backupKey,
  }) {
    try {
      if (backupKey.length != V2Envelope.keyLength) {
        throw RecoverBullException('32 bytes expected for the backup key');
      }

      final fileKey = V2Envelope.deriveFileKey(
        vaultKey: backupKey,
        backupId: backup.id,
      );
      try {
        final plaintext = V2Envelope.open(
          key: fileKey,
          envelope: backup.ciphertext,
          aad: V2Envelope.fileAad(backup.id),
        );
        if (plaintext.isEmpty) {
          throw RecoverBullException('Backup data cannot be empty');
        }
        return plaintext;
      } finally {
        fileKey.fillRange(0, fileKey.length, 0);
      }
    } catch (e) {
      if (e is RecoverBullException) rethrow;
      throw RecoverBullException('Failed to restore backup: ${e.toString()}');
    }
  }
}

import 'package:recoverbull/recoverbull.dart';
import 'package:recoverbull/src/services/encryption.dart';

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
      if (backupId.length != 32) {
        throw RecoverBullException('32 bytes expected for the backup id');
      }

      if (secret.isEmpty) {
        throw RecoverBullException('Backup data cannot be empty');
      }

      if (secret.length > BullBackup.maxPlaintextBytes) {
        throw RecoverBullException(
          'Backup data exceeds ${BullBackup.maxPlaintextBytes} bytes',
        );
      }

      if (backupKey.length != 32) {
        throw RecoverBullException('32 bytes expected for the backup key');
      }

      final encryption = EncryptionService.encrypt(
        key: backupKey,
        plaintext: secret,
      );

      return PasskeyBackup(
        createdAt: createdAt.millisecondsSinceEpoch,
        id: backupId,
        ciphertext: EncryptionService.mergeBytes(encryption),
        path: path,
        rpId: rpId,
        credentialId: credentialId,
      );
    } catch (e) {
      if (e is RecoverBullException) rethrow;
      throw RecoverBullException(
        'Failed to create passkey backup: ${e.toString()}',
      );
    }
  }

  /// Restores data from an encrypted backup using a provided backup key.
  ///
  /// Accepts either container format: version 1 ([BullBackup]) and version 2
  /// ([PasskeyBackup]) share the same ciphertext layout, so the same backup
  /// key decrypts both.
  ///
  /// Parameters:
  /// - `backup` the encrypted backup container
  /// - `backupkey` encryption key to decrypt the backup
  static List<int> restoreBackup({
    required BackupContainer backup,
    required List<int> backupKey,
  }) {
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
}

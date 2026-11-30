import 'package:recoverbull/recoverbull.dart' as sdk;

/// Wire fields for the published encrypted-backup formats.
///
/// The model stays a pure data holder. It parses both versions through the
/// format library's [sdk.BackupContainer] dispatch and serializes through the
/// versioned container constructors, so the exact PR2 field order, hex and
/// base64url encoding are preserved without a hand-written map.
final class EncryptedVaultModel {
  final int createdAt;
  final List<int> id;
  final List<int> ciphertext;

  /// Version 1 password salt, null in a version 2 model.
  final List<int>? salt;

  /// Version 2 canonical relying-party ID, null in a version 1 model.
  final String? rpId;

  /// Version 2 raw credential ID bytes, null in a version 1 model.
  final List<int>? credentialId;

  final String? path;

  const EncryptedVaultModel._({
    required this.createdAt,
    required this.id,
    required this.ciphertext,
    this.salt,
    this.rpId,
    this.credentialId,
    this.path,
  });

  factory EncryptedVaultModel.v1({
    required int createdAt,
    required List<int> id,
    required List<int> ciphertext,
    required List<int> salt,
    String? path,
  }) => EncryptedVaultModel._(
    createdAt: createdAt,
    id: id,
    ciphertext: ciphertext,
    salt: salt,
    path: path,
  );

  factory EncryptedVaultModel.passkey({
    required int createdAt,
    required List<int> id,
    required List<int> ciphertext,
    required String rpId,
    required List<int> credentialId,
    String? path,
  }) {
    // Reuse the format library's version 2 bounds instead of copying them.
    sdk.PasskeyBackup(
      createdAt: createdAt,
      id: id,
      ciphertext: ciphertext,
      path: path,
      rpId: rpId,
      credentialId: credentialId,
    );
    return EncryptedVaultModel._(
      createdAt: createdAt,
      id: id,
      ciphertext: ciphertext,
      rpId: rpId,
      credentialId: credentialId,
      path: path,
    );
  }

  factory EncryptedVaultModel.fromFile(String file) {
    final backup = sdk.BackupContainer.fromJson(file);
    if (backup.createdAt.abs() > 8640000000000000) {
      throw const FormatException('Invalid vault timestamp');
    }
    return switch (backup) {
      sdk.PasskeyBackup() => EncryptedVaultModel.passkey(
        createdAt: backup.createdAt,
        id: backup.id,
        ciphertext: backup.ciphertext,
        rpId: backup.rpId,
        credentialId: backup.credentialId,
        path: backup.path,
      ),
      sdk.BullBackup() => EncryptedVaultModel.v1(
        createdAt: backup.createdAt,
        id: backup.id,
        ciphertext: backup.ciphertext,
        salt: backup.salt,
        path: backup.path,
      ),
    };
  }

  String toFile() {
    final passwordSalt = salt;
    if (passwordSalt != null) {
      return sdk.BullBackup(
        createdAt: createdAt,
        id: id,
        ciphertext: ciphertext,
        salt: passwordSalt,
        path: path,
      ).toJson();
    }
    final relyingParty = rpId;
    final credential = credentialId;
    if (relyingParty == null || credential == null) {
      throw StateError('Invalid vault model');
    }
    return sdk.PasskeyBackup(
      createdAt: createdAt,
      id: id,
      ciphertext: ciphertext,
      path: path,
      rpId: relyingParty,
      credentialId: credential,
    ).toJson();
  }
}

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:bip85_entropy/bip85_entropy.dart';
import 'package:meta/meta.dart';
import 'package:pointycastle/export.dart';

/// Package-private metadata envelope cryptography. Call on a worker isolate.
final class MetadataBackupCrypto {
  static const _keyLabel = 'bull/metadata-backup/v1/file/aes-256-gcm/key';
  static const _aadLabel = 'bull/metadata-backup/v1/file/aes-256-gcm/aad';
  static final _application = CustomApplication.fromNumber(1608);
  static final _pathPattern = RegExp(r"^1608'/1'/(0|[1-9][0-9]{0,9})'$");

  @internal
  const MetadataBackupCrypto();

  /// Parses and canonically validates before any seed is read.
  MetadataEnvelope? parse(Uint8List bytes) {
    try {
      final text = ascii.decode(bytes);
      final decoded = jsonDecode(text);
      if (decoded is! Map<String, dynamic> ||
          decoded.length != 3 ||
          decoded['version'] != 1 ||
          decoded['version'] is! int ||
          decoded['path'] is! String ||
          decoded['ciphertext'] is! String) {
        return null;
      }
      final path = decoded['path'] as String;
      final match = _pathPattern.firstMatch(path);
      if (match == null) return null;
      final index = int.tryParse(match[1] ?? '');
      if (index == null || index > 0x7fffffff) return null;
      final sealed = base64.decode(decoded['ciphertext'] as String);
      if (sealed.length < 28) return null;
      if (jsonEncode({
            'version': 1,
            'path': path,
            'ciphertext': base64.encode(sealed),
          }) !=
          text) {
        return null;
      }
      return MetadataEnvelope(path, sealed);
    } on FormatException {
      return null;
    }
  }

  /// Seals under [path], the reservation the caller recorded and serialized.
  /// The nonce is fresh for every file; the path is authenticated as AAD.
  Uint8List seal(String root, Uint8List plaintext, String path) {
    final random = Random.secure();
    final nonce = Uint8List.fromList(
      List.generate(12, (_) => random.nextInt(256)),
    );
    return sealWithNonce(root, plaintext, path, nonce);
  }

  /// Deterministic seam for package tests, never exported by a public library.
  Uint8List sealWithNonce(
    String root,
    Uint8List plaintext,
    String path,
    Uint8List nonce,
  ) {
    final match = _pathPattern.firstMatch(path);
    final index = match == null ? null : int.tryParse(match[1] ?? '');
    if (index == null || index > 0x7fffffff || nonce.length != 12) {
      throw const FormatException('invalid metadata encryption parameters');
    }
    final key = _key(root, path);
    try {
      final cipher = GCMBlockCipher(AESEngine())
        ..init(true, AEADParameters(KeyParameter(key), 128, nonce, _aad(path)));
      final ciphertext = cipher.process(plaintext);
      return Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'version': 1,
            'path': path,
            'ciphertext': base64.encode([...nonce, ...ciphertext]),
          }),
        ),
      );
    } finally {
      key.fillRange(0, key.length, 0);
    }
  }

  Uint8List? open(String root, MetadataEnvelope envelope) {
    final key = _key(root, envelope.path);
    try {
      final nonce = Uint8List.sublistView(envelope.sealed, 0, 12);
      final ciphertext = Uint8List.sublistView(envelope.sealed, 12);
      final cipher = GCMBlockCipher(AESEngine())
        ..init(
          false,
          AEADParameters(KeyParameter(key), 128, nonce, _aad(envelope.path)),
        );
      try {
        return cipher.process(ciphertext);
      } on InvalidCipherTextException {
        return null;
      }
    } finally {
      key.fillRange(0, key.length, 0);
    }
  }

  Uint8List _key(String root, String path) {
    final entropy = Bip85Entropy.derive(
      xprvBase58: root,
      application: _application,
      path: path.substring("1608'/".length),
    );
    final ikm = Uint8List.fromList(entropy.sublist(0, 32));
    try {
      final hkdf = HKDFKeyDerivator(SHA256Digest())
        ..init(
          HkdfParameters(
            ikm,
            32,
            null,
            Uint8List.fromList(ascii.encode(_keyLabel)),
          ),
        );
      return hkdf.process(Uint8List(0));
    } finally {
      entropy.fillRange(0, entropy.length, 0);
      ikm.fillRange(0, ikm.length, 0);
    }
  }

  Uint8List _aad(String path) {
    final label = ascii.encode(_aadLabel);
    final length = ByteData(4)..setUint32(0, label.length);
    return Uint8List.fromList([
      ...length.buffer.asUint8List(),
      ...label,
      ...utf8.encode(path),
    ]);
  }
}

final class MetadataEnvelope {
  final String path;
  final Uint8List sealed;

  @internal
  const MetadataEnvelope(this.path, this.sealed);
}

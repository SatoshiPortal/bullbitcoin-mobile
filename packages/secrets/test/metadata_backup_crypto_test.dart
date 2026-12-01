import 'dart:convert';
import 'dart:typed_data';

import 'package:bip85_entropy/bip85_entropy.dart';
import 'package:convert/convert.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pointycastle/export.dart';
import 'package:secrets/src/crypto/backups/metadata_backup.dart';

const _root =
    'xprv9s21ZrQH143K2LBWUUQRFXhucrQqBpKdRRxNVq2zBqsx8HVqFk2uYo8kmbaLL'
    'HRdqtQpUm98uKfu3vca1LqdGhUtyoFnCNkfmXRyPXLjbKb';
const _path = "1608'/1'/42'";
const _vector =
    '{"version":1,"path":"1608\'/1\'/42\'","ciphertext":"AAECAwQFBgcICQoLAAhwwljniDLQCT8hLfnxT04OSEcoOnLIr+RMyV8="}';

void main() {
  const crypto = MetadataBackupCrypto();
  Uint8List bytes(String value) => Uint8List.fromList(utf8.encode(value));

  // Independently derived with Python hashlib/hmac and cryptography AESGCM
  // from the public BIP85 specification xprv. Entropy (64 bytes):
  // 7ac78c46f82da35f8ede5a5fd304c3d03742aed0b4b2cc833b06c1b5f65cf0f72e4c2286436270e93e9e3a5fba6fd3be5f56390eb309d9ed9889c6a464e0e77a
  // HKDF key: 561ef4a298b95401c9a8679ac4598feb347fe22ba9416a5fdc5bca9e87378283
  // AAD: 0000002c62756c6c2f6d657461646174612d6261636b75702f76312f66696c652f6165732d3235362d67636d2f61616431363038272f31272f343227
  test('pins intermediate BIP85, HKDF and AAD vector values', () {
    final entropy = Bip85Entropy.derive(
      xprvBase58: _root,
      application: CustomApplication.fromNumber(1608),
      path: "1'/42'",
    );
    expect(
      hex.encode(entropy),
      '7ac78c46f82da35f8ede5a5fd304c3d03742aed0b4b2cc833b06c1b5f65cf0f72e4c2286436270e93e9e3a5fba6fd3be5f56390eb309d9ed9889c6a464e0e77a',
    );
    final hkdf = HKDFKeyDerivator(SHA256Digest())
      ..init(
        HkdfParameters(
          Uint8List.fromList(entropy.sublist(0, 32)),
          32,
          null,
          bytes('bull/metadata-backup/v1/file/aes-256-gcm/key'),
        ),
      );
    expect(
      hex.encode(hkdf.process(Uint8List(0))),
      '561ef4a298b95401c9a8679ac4598feb347fe22ba9416a5fdc5bca9e87378283',
    );
    final label = ascii.encode('bull/metadata-backup/v1/file/aes-256-gcm/aad');
    final length = ByteData(4)..setUint32(0, label.length);
    expect(
      hex.encode([
        ...length.buffer.asUint8List(),
        ...label,
        ...utf8.encode(_path),
      ]),
      '0000002c62756c6c2f6d657461646174612d6261636b75702f76312f66696c652f6165732d3235362d67636d2f61616431363038272f31272f343227',
    );
  });

  test('matches independently recomputed BIP85, HKDF and GCM vector', () {
    final sealed = crypto.sealWithNonce(
      _root,
      bytes('metadata test'),
      _path,
      Uint8List.fromList(List.generate(12, (i) => i)),
    );
    expect(utf8.decode(sealed), _vector);
    final parsed = crypto.parse(sealed);
    expect(parsed, isNotNull);
    expect(
      crypto.open(_root, parsed as MetadataEnvelope),
      bytes('metadata test'),
    );
  });

  test('rejects noncanonical and invalid envelopes', () {
    final invalid = [
      ' $_vector',
      '\uFEFF$_vector',
      '$_vector\n',
      _vector.replaceFirst('"version":1', '"version":1,"version":1'),
      _vector.replaceFirst('"version":1', '"version":1,"extra":1'),
      _vector.replaceFirst('"version":1', '"version":1.0'),
      _vector.replaceFirst("1608'/1'/42'", "1608'/0'/42'"),
      _vector.replaceFirst("1608'/1'/42'", "1608'/1'/042'"),
      _vector.replaceFirst("1608'/1'/42'", "1608'/1'/2147483648'"),
      _vector.replaceFirst("1608'/1'/42'", "m/1608'/1'/42'"),
      _vector.replaceFirst('MyV8=', 'MyV8'),
      '{"version":1,"path":"1608\'/1\'/42\'","ciphertext":"AA=="}',
      '{"path":"1608\'/1\'/42\'","version":1,"ciphertext":"AAECAwQFBgcICQoLAAhwwljniDLQCT8hLfnxT04OSEcoOnLIr+RMyV8="}',
    ];
    for (final value in invalid) {
      expect(crypto.parse(bytes(value)), isNull, reason: value);
    }
  });

  test('rejects authenticated path and tag changes and truncation', () {
    final pathChanged = _vector.replaceFirst("1608'/1'/42'", "1608'/1'/43'");
    final parsed = crypto.parse(bytes(pathChanged));
    expect(parsed, isNotNull);
    expect(crypto.open(_root, parsed as MetadataEnvelope), isNull);
    final json = jsonDecode(_vector) as Map<String, dynamic>;
    final ciphertext = base64.decode(json['ciphertext'] as String);
    ciphertext[ciphertext.length - 1] ^= 1;
    json['ciphertext'] = base64.encode(ciphertext);
    final tagChanged = crypto.parse(bytes(jsonEncode(json)));
    expect(crypto.open(_root, tagChanged as MetadataEnvelope), isNull);
    json['ciphertext'] = base64.encode(
      ciphertext.sublist(0, ciphertext.length - 1),
    );
    final truncated = crypto.parse(bytes(jsonEncode(json)));
    expect(crypto.open(_root, truncated as MetadataEnvelope), isNull);
  });

  test('fresh seals use the requested path and an independent nonce', () {
    final first = crypto.parse(
      crypto.seal(_root, bytes('same'), "1608'/1'/7'"),
    );
    final second = crypto.parse(
      crypto.seal(_root, bytes('same'), "1608'/1'/7'"),
    );
    expect(first, isNotNull);
    expect(second, isNotNull);
    final a = first as MetadataEnvelope;
    final b = second as MetadataEnvelope;
    expect(a.path, "1608'/1'/7'");
    expect(b.path, "1608'/1'/7'");
    expect(a.sealed.sublist(0, 12), isNot(b.sealed.sublist(0, 12)));
    expect(crypto.open(_root, a), bytes('same'));
    expect(crypto.open(_root, b), bytes('same'));
  });

  test('seals refuse a path outside the metadata branch', () {
    for (final path in ["1608'/0'/7'", "1608'/1'/07'", "m/1608'/1'/7'"]) {
      expect(
        () => crypto.seal(_root, bytes('same'), path),
        throwsFormatException,
        reason: path,
      );
    }
  });
}

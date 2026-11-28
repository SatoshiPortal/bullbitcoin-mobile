import 'package:flutter_test/flutter_test.dart';
import 'package:scan_anything/src/domain/scanned_formats.dart';

void main() {
  group('recovery phrase', () {
    test('a valid BIP39 phrase is recognized', () {
      expect(
        ScannedFormats.isRecoveryPhrase(
          'abandon abandon abandon abandon abandon abandon '
          'abandon abandon abandon abandon abandon about',
        ),
        isTrue,
      );
    });

    test('a phrase with a wrong checksum is not', () {
      expect(
        ScannedFormats.isRecoveryPhrase(List.filled(12, 'abandon').join(' ')),
        isFalse,
      );
    });

    test('a Standard SeedQR is recognized', () {
      expect(
        ScannedFormats.isRecoveryPhrase(
          '000000000000000000000000000000000000000000000003',
        ),
        isTrue,
      );
    });

    test('digits with a word index over 2047 are not a SeedQR', () {
      expect(ScannedFormats.isRecoveryPhrase('9' * 48), isFalse);
    });
  });

  test('private keys are recognized', () {
    expect(
      ScannedFormats.isPrivateKey(
        '5HueCGU8rMjxEXxiPuD5BDku4MkFqeZyd4dZ1jvhTVqvbTLvyTJ',
      ),
      isTrue,
    );
    expect(
      ScannedFormats.isPrivateKey(
        'xprv9s21ZrQH143K3QTDL4LXw2F7HEK3wJUD2nW2nRk4stbPy6cq3jPPqjiChkVvvNKmPGJxWUtg6LnF5kejMRNNU3TGtRBeJgk33yuGBxrMPHi',
      ),
      isTrue,
    );
  });

  test('a txid is 64 hex characters, a raw transaction is longer', () {
    final txid = 'a' * 64;
    expect(ScannedFormats.isTransactionId(txid), isTrue);
    expect(ScannedFormats.isRawTransactionCandidate(txid), isFalse);
    expect(ScannedFormats.isRawTransactionCandidate('ab' * 40), isTrue);
    expect(ScannedFormats.isRawTransactionCandidate('abc' * 31), isFalse);
  });
}

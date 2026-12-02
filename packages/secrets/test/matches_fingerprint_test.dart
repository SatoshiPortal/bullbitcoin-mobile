import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';

import 'result_helpers.dart';

/// The storage-free comparison a member that owns its own key material uses.
///
/// The fingerprints are the published BIP39 vector (`73c5da0a`) and the two
/// pinned in `fingerprint_vectors_test.dart`, so the comparison is checked
/// against derivation, not against itself.
void main() {
  final abandon = List.filled(11, 'abandon') + ['about'];
  const zoo = [
    'zoo', 'zoo', 'zoo', 'zoo', 'zoo', 'zoo', //
    'zoo', 'zoo', 'zoo', 'zoo', 'zoo', 'wrong',
  ];

  test('the words that derive the fingerprint match it', () async {
    expect(
      ok(
        await Secrets.matchesFingerprint(
          words: abandon,
          language: Language.english,
          expected: Fingerprint('73c5da0a'),
        ),
      ),
      isTrue,
    );
  });

  test('the passphrase is part of the derivation', () async {
    expect(
      ok(
        await Secrets.matchesFingerprint(
          words: zoo,
          language: Language.english,
          passphrase: 'TREZOR',
          expected: Fingerprint('128d6f17'),
        ),
      ),
      isTrue,
      reason: 'the stored passphrase belongs to the fingerprint',
    );
    expect(
      ok(
        await Secrets.matchesFingerprint(
          words: zoo,
          language: Language.english,
          passphrase: 'TREZOR',
          expected: Fingerprint('3f635a63'),
        ),
      ),
      isFalse,
      reason: 'the same words without the passphrase are another wallet',
    );
  });

  test('another fingerprint is a mismatch, not a failure', () async {
    expect(
      ok(
        await Secrets.matchesFingerprint(
          words: abandon,
          language: Language.english,
          expected: Fingerprint('00000000'),
        ),
      ),
      isFalse,
    );
  });

  test(
    'words that are not a mnemonic are an invalid-mnemonic failure',
    () async {
      for (final words in [
        List.filled(11, 'abandon') + ['abandon'],
        List.filled(12, 'zzzz'),
        abandon.sublist(1),
      ]) {
        final failure = err(
          await Secrets.matchesFingerprint(
            words: words,
            language: Language.english,
            expected: Fingerprint('73c5da0a'),
          ),
        );
        expect(
          failure,
          isA<InvalidMnemonicFailure>(),
          reason: '${words.length} words are refused before any comparison',
        );
      }
    },
  );
}

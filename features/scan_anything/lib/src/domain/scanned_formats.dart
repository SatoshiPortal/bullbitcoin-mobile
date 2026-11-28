import 'package:bip39_mnemonic/bip39_mnemonic.dart' as bip39;

/// Recognizes what no owner parser covers: secrets to refuse, txids and raw
/// transaction candidates. Pure and stateless.
abstract final class ScannedFormats {
  static const _mnemonicLengths = {12, 15, 18, 21, 24};

  static final _txid = RegExp(r'^[0-9a-fA-F]{64}$');
  static final _hex = RegExp(r'^[0-9a-fA-F]+$');
  static final _seedQr = RegExp(r'^(\d{48}|\d{96})$');
  static final _extendedPrivateKey = RegExp(
    r'(?<![A-Za-z0-9])[xyztuvXYZTUV]prv[1-9A-HJ-NP-Za-km-z]{20,}',
  );
  static final _wif = RegExp(r'^[5KLc9][1-9A-HJ-NP-Za-km-z]{50,51}$');
  static final _extendedPublicKey = RegExp(
    r'(?<![A-Za-z0-9])[xyztuvXYZTUV]pub[1-9A-HJ-NP-Za-km-z]{20,}',
  );

  /// BIP39 words of a valid phrase in any wordlist, or a Standard SeedQR.
  static bool isRecoveryPhrase(String text) {
    if (_seedQr.hasMatch(text)) {
      for (var i = 0; i < text.length; i += 4) {
        if (int.parse(text.substring(i, i + 4)) > 2047) return false;
      }
      return true;
    }
    final words = text
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .map((word) => word.toLowerCase())
        .toList();
    if (!_mnemonicLengths.contains(words.length)) return false;
    for (final language in bip39.Language.values) {
      if (!words.every(language.isValid)) continue;
      try {
        bip39.Mnemonic.fromWords(words: words, language: language);
        return true;
      } on bip39.MnemonicException {
        continue;
      }
    }
    return false;
  }

  static bool isPrivateKey(String text) =>
      _extendedPrivateKey.hasMatch(text) || _wif.hasMatch(text);

  static bool isTransactionId(String text) => _txid.hasMatch(text);

  /// Even-length hex longer than a txid: a candidate raw transaction.
  static bool isRawTransactionCandidate(String text) =>
      text.length > 64 && text.length.isEven && _hex.hasMatch(text);

  static bool hasExtendedPublicKey(String text) =>
      _extendedPublicKey.hasMatch(text);
}

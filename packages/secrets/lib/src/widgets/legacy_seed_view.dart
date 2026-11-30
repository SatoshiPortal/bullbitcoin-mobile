import 'package:bip39_mnemonic/bip39_mnemonic.dart' show Language;
import 'package:flutter/widgets.dart';
import 'package:secrets/src/domain/domain.dart';
import 'package:secrets/src/widgets/painted_text.dart';

/// The mark painted for one ordinary space of a legacy passphrase.
///
/// U+00B7 MIDDLE DOT, which the app's type family covers, so the mark paints
/// without a fallback font. The sealed renderer gives a space no ink of its
/// own, so without a mark a leading, trailing or repeated space would be
/// invisible and the user could not count the spaces to type back.
const _passphraseSpaceMark = '\u00b7';

/// [passphrase] with every ordinary U+0020 replaced by [_passphraseSpaceMark].
///
/// Only U+0020 changes: a tab, a no-break space and a newline stay exactly as
/// stored. The replacement is one rune for one, so the painted length still
/// reveals nothing beyond the character count the renderer already sizes from.
String _withVisibleSpaces(String passphrase) =>
    passphrase.replaceAll(' ', _passphraseSpaceMark);

/// Shows one readable legacy seed without handing its material to the caller.
///
/// The same seal as `MnemonicView`: words, passphrase and raw hex are painted,
/// the semantics tree is excluded, and the host can place this widget but
/// cannot read its text. The handle it renders is bound to the rescue that
/// produced it, so a view rebuilt after that rescue closed renders nothing.
///
/// A seed the previous install stored as raw bytes has no phrase. It is shown
/// as its lowercase hex, under [bytesLabel] when the host provides one, so the
/// wallet can be restored from that value; the rescue never invents words for
/// it.
final class LegacySeedView extends StatelessWidget {
  final LegacySeed seed;

  /// Text style for the words, the passphrase and the raw hex.
  final TextStyle? style;

  /// Shown above the passphrase when there is one.
  final String? passphraseLabel;
  final TextStyle? passphraseLabelStyle;

  /// Whether to paint the passphrase.
  final bool showPassphrase;

  /// Safe copy explaining the mark painted for each ordinary space.
  ///
  /// Every U+0020 of a painted passphrase is drawn as `·`, so the hint is
  /// shown under a passphrase that contains one and stays absent otherwise.
  /// It is ordinary copy, not secret material, so it sits outside the seal.
  final String? passphraseSpaceHint;

  /// Shown above the raw seed's hex when it was stored as bytes.
  final String? bytesLabel;

  const LegacySeedView({
    super.key,
    required this.seed,
    this.style,
    this.passphraseLabel,
    this.passphraseLabelStyle,
    this.showPassphrase = false,
    this.passphraseSpaceHint,
    this.bytesLabel,
  });

  @override
  Widget build(BuildContext context) {
    final material = seed.sealedMaterial;
    if (material == null) return const SizedBox.shrink();
    return switch (material) {
      LegacyBytesMaterial(:final bytes) => ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (bytesLabel case final label?)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(label, style: passphraseLabelStyle ?? style),
              ),
            PaintedSeedHex(bytes, style: style),
          ],
        ),
      ),
      LegacyMnemonicMaterial(:final words, :final passphrase) => _mnemonic(
        words,
        passphrase,
      ),
    };
  }

  /// The words, then the passphrase and its copy when the host asks for them.
  ///
  /// The secret stays inside one `ExcludeSemantics`, so the words and the
  /// passphrase never reach the semantics tree. [passphraseSpaceHint] carries
  /// no part of the value, so it is placed outside that seal and a reader can
  /// hear what the mark means.
  Widget _mnemonic(List<String> words, String? passphrase) {
    final hint = _spaceHint(passphrase);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              PaintedMnemonic(words, language: Language.english, style: style),
              if (showPassphrase)
                if (passphrase case final pass? when pass.isNotEmpty) ...[
                  if (passphraseLabel case final label?)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(label, style: passphraseLabelStyle ?? style),
                    ),
                  PaintedPassphrase(_withVisibleSpaces(pass), style: style),
                ],
            ],
          ),
        ),
        if (hint != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(hint, style: passphraseLabelStyle ?? style),
          ),
      ],
    );
  }

  /// The host's copy, only while a mark is actually painted.
  ///
  /// Kept to a passphrase that is shown and holds an ordinary space: copy
  /// about a mark the user cannot see would describe nothing.
  String? _spaceHint(String? passphrase) {
    final hint = passphraseSpaceHint;
    if (hint == null || hint.isEmpty) return null;
    if (!showPassphrase || passphrase == null) return null;
    if (!passphrase.contains(' ')) return null;
    return hint;
  }
}

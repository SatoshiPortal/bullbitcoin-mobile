import 'package:bip39_mnemonic/bip39_mnemonic.dart' show Language;
import 'package:flutter/widgets.dart';
import 'package:secrets/src/domain/domain.dart';
import 'package:secrets/src/widgets/painted_text.dart';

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

  /// Shown above the raw seed's hex when it was stored as bytes.
  final String? bytesLabel;

  const LegacySeedView({
    super.key,
    required this.seed,
    this.style,
    this.passphraseLabel,
    this.passphraseLabelStyle,
    this.showPassphrase = false,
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
      LegacyMnemonicMaterial(:final words, :final passphrase) =>
        ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              PaintedMnemonic(words, language: Language.english, style: style),
              if (showPassphrase &&
                  passphrase != null &&
                  passphrase.isNotEmpty) ...[
                if (passphraseLabel case final label?)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(label, style: passphraseLabelStyle ?? style),
                  ),
                PaintedPassphrase(passphrase, style: style),
              ],
            ],
          ),
        ),
    };
  }
}

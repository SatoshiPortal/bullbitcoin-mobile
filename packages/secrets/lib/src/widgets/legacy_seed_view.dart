import 'package:bip39_mnemonic/bip39_mnemonic.dart' show Language;
import 'package:flutter/widgets.dart';
import 'package:secrets/src/domain/domain.dart';
import 'package:secrets/src/widgets/painted_text.dart';

/// Shows one legacy recovery phrase without handing its words to the caller.
///
/// The same seal as `MnemonicView`: the words are painted and kept out of the
/// semantics tree, and the host can place this widget but cannot read its text.
/// There is no copy action and nothing else to read here: the phrase is the
/// whole value this rescue serves.
///
/// The handle it renders is bound to the rescue that produced it, so a view
/// rebuilt after that rescue closed renders nothing.
final class LegacySeedView extends StatelessWidget {
  final LegacySeed seed;

  /// Text style for the words.
  final TextStyle? style;

  const LegacySeedView({super.key, required this.seed, this.style});

  @override
  Widget build(BuildContext context) {
    final words = seed.sealedWords;
    if (words == null || words.isEmpty) return const SizedBox.shrink();
    return ExcludeSemantics(
      child: PaintedMnemonic(words, language: Language.english, style: style),
    );
  }
}

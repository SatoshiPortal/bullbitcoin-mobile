import 'dart:async';

import 'package:bip39_mnemonic/bip39_mnemonic.dart' show Language;
import 'package:bull_ui/bull_ui.dart'
    show BullButton, BullButtonSize, BullSnackBar;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Icons;
import 'package:secrets/src/domain/domain.dart';
import 'package:secrets/src/widgets/painted_text.dart';

/// Shows one readable legacy seed without handing its material to the caller.
///
/// The same seal as `MnemonicView`: the words, the raw hex and the passphrase
/// label are painted and kept out of the semantics tree, and the host can place
/// this widget but cannot read its text. Only the generic copy control is
/// exposed to a reader, because it is the only way to obtain the passphrase in
/// this view; its localized name carries no part of the value. The handle it
/// renders is bound to the rescue that produced it, so a view rebuilt after
/// that rescue closed renders nothing.
///
/// A passphrase is not painted. It is offered as one copy action that puts the
/// stored string on the clipboard unchanged, so a leading, trailing or repeated
/// space cannot be misread and the widget never implies which characters the
/// secret holds. The action appears whenever the passphrase is shown and not
/// empty, which is already visible state, and its presence, its label and its
/// semantics do not depend on the characters. A tap asks the host whether it
/// still permits a copy, then resolves the handle again before it writes, so an
/// action that outlives either the permission or the rescue copies nothing. See
/// the clipboard tradeoff in this package's README.
///
/// A seed the previous install stored as raw bytes has no phrase. It is shown
/// as its lowercase hex, under [bytesLabel] when the host provides one, so the
/// wallet can be restored from that value; the rescue never invents words for
/// it.
final class LegacySeedView extends StatelessWidget {
  final LegacySeed seed;

  /// Text style for the words and the raw hex.
  final TextStyle? style;

  /// Shown above the passphrase when there is one.
  final String? passphraseLabel;
  final TextStyle? passphraseLabelStyle;

  /// Whether to offer the passphrase's copy action.
  final bool showPassphrase;

  /// Localized label of the copy action offered for a shown passphrase.
  ///
  /// Required whenever [showPassphrase] is true: the action is named by this
  /// string, and an unnamed control would leave a reader unable to use it. The
  /// package owns no localized copy, so the host supplies it.
  final String? passphraseCopyLabel;

  /// Localized confirmation shown after the passphrase reaches the clipboard.
  ///
  /// It must not contain any part of the value. Required with
  /// [passphraseCopyLabel].
  final String? passphraseCopiedMessage;

  /// Shown above the raw seed's hex when it was stored as bytes.
  final String? bytesLabel;

  /// Whether the host still permits the shown passphrase to be copied.
  ///
  /// Read when a tap is delivered, never captured at build: the host's
  /// screen-capture permission can be revoked between the build that produced
  /// the action and the tap, with no rebuild in between. A `false` answer
  /// writes nothing and confirms nothing. Required whenever [showPassphrase]
  /// is true, because a passphrase may only leave the seal on a permission
  /// confirmed for the moment of delivery.
  final bool Function()? canCopyPassphrase;

  const LegacySeedView({
    super.key,
    required this.seed,
    this.style,
    this.passphraseLabel,
    this.passphraseLabelStyle,
    this.showPassphrase = false,
    this.passphraseCopyLabel,
    this.passphraseCopiedMessage,
    this.canCopyPassphrase,
    this.bytesLabel,
  }) : assert(
         !showPassphrase ||
             (passphraseCopyLabel != null &&
                 passphraseCopiedMessage != null &&
                 canCopyPassphrase != null),
         'A shown passphrase needs the localized copy label, confirmation and '
         'permission predicate',
       );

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
        context,
        words,
        passphrase,
      ),
    };
  }

  /// The words, then the passphrase's copy action when the host asks for it.
  ///
  /// The secret stays inside one `ExcludeSemantics`, so neither the words nor
  /// the passphrase label reach the semantics tree. [passphraseCopyLabel] and
  /// [passphraseCopiedMessage] carry no part of the value, so the action sits
  /// outside that seal and a reader can find and use it. The action is built
  /// from the handle, not from the value: it resolves the value when a tap
  /// reaches it.
  Widget _mnemonic(
    BuildContext context,
    List<String> words,
    String? passphrase,
  ) {
    final copyLabel = passphraseCopyLabel;
    final copiedMessage = passphraseCopiedMessage;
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
                if (passphrase case final pass? when pass.isNotEmpty)
                  if (passphraseLabel case final label?)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(label, style: passphraseLabelStyle ?? style),
                    ),
            ],
          ),
        ),
        if (showPassphrase)
          if (passphrase case final pass? when pass.isNotEmpty)
            if (copyLabel case final label?)
              if (copiedMessage case final message?)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: BullButton.secondary(
                    label: label,
                    iconData: Icons.copy_sharp,
                    size: BullButtonSize.small,
                    onPressed: () =>
                        unawaited(_copyPassphrase(context, message)),
                  ),
                ),
      ],
    );
  }

  /// Puts the shown passphrase on the clipboard unchanged and confirms it.
  ///
  /// The value goes from the sealed handle straight to the platform clipboard:
  /// it is never returned, logged, painted or placed in this widget's tree.
  /// The host's permission is read first, then the handle is resolved here, at
  /// delivery, because the action outlives the build that produced it: a tap
  /// can arrive after a lock revoked the rescue or the host lost capture
  /// protection, with no rebuild in between. A refused permission, an expired
  /// handle, or one whose material no longer holds a shown non-empty passphrase
  /// copies and confirms nothing. Nothing is awaited between that check and the
  /// clipboard write, so neither the permission nor the value waits in a live
  /// local across an asynchronous gap.
  ///
  /// The confirmation is the host's constant sentence, because naming the
  /// value — or revealing whether it copied a space — would undo the seal.
  Future<void> _copyPassphrase(
    BuildContext context,
    String copiedMessage,
  ) async {
    if (canCopyPassphrase?.call() != true) return;
    final material = seed.sealedMaterial;
    final passphrase = material is LegacyMnemonicMaterial
        ? material.passphrase
        : null;
    if (passphrase == null || passphrase.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: passphrase));
    if (!context.mounted) return;
    BullSnackBar.show(context, message: copiedMessage);
  }
}

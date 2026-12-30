import 'package:material_ui/material_ui.dart';

import '../buttons/bull_text_link.dart';
import 'bull_status_block.dart';
import 'copy_with_feedback.dart';

/// A value that copies its full text without opening an intermediate sheet.
final class BullCopyValue extends StatelessWidget {
  final String value;
  final String copiedMessage;
  final String? text;
  final String? semanticsLabel;
  final BullStatusTone? tone;
  final TextAlign textAlign;

  /// Keeps [value] on one line: when it does not fit, its middle gives way to
  /// "…" so both ends stay readable, as an address under a QR code. The whole
  /// value is still what a tap or long press copies.
  final bool oneLine;

  /// Draws the value at caption size, for a dense row such as a coin's.
  final bool small;

  /// Whether a long press copies too. Turn it off inside a row that has its own long press, such as a coin's selection; a tap still copies.
  final bool copyOnLongPress;

  const BullCopyValue({
    super.key,
    required this.value,
    required this.copiedMessage,
    this.text,
    this.semanticsLabel,
    this.tone,
    this.textAlign = TextAlign.start,
    this.oneLine = false,
    this.small = false,
    this.copyOnLongPress = true,
  });

  @override
  Widget build(BuildContext context) => BullTextLink(
    text: oneLine ? value : text ?? value,
    oneLine: oneLine,
    small: small,
    tone: tone,
    semanticsLabel: semanticsLabel,
    textAlign: textAlign,
    copyValue: copyOnLongPress ? value : null,
    copiedMessage: copiedMessage,
    onTap: () => copyWithFeedback(context, value, copiedMessage),
  );
}

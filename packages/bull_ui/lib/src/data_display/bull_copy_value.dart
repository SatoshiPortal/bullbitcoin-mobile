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

  const BullCopyValue({
    super.key,
    required this.value,
    required this.copiedMessage,
    this.text,
    this.semanticsLabel,
    this.tone,
    this.textAlign = TextAlign.start,
  });

  @override
  Widget build(BuildContext context) => BullTextLink(
    text: text ?? value,
    tone: tone,
    semanticsLabel: semanticsLabel,
    textAlign: textAlign,
    copyValue: value,
    copiedMessage: copiedMessage,
    onTap: () => copyWithFeedback(context, value, copiedMessage),
  );
}

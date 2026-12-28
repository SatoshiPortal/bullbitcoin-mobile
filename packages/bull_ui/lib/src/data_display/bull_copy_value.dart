import 'package:material_ui/material_ui.dart';

import '../buttons/bull_text_link.dart';
import '../theme/bull_typography.dart';
import 'bull_status_block.dart';
import 'bull_value_viewer.dart';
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

  const BullCopyValue({
    super.key,
    required this.value,
    required this.copiedMessage,
    this.text,
    this.semanticsLabel,
    this.tone,
    this.textAlign = TextAlign.start,
    this.oneLine = false,
  });

  Widget _link(BuildContext context, String shown) => BullTextLink(
    text: shown,
    tone: tone,
    semanticsLabel: semanticsLabel,
    textAlign: textAlign,
    copyValue: value,
    copiedMessage: copiedMessage,
    onTap: () => copyWithFeedback(context, value, copiedMessage),
  );

  @override
  Widget build(BuildContext context) {
    if (!oneLine) return _link(context, text ?? value);
    return LayoutBuilder(
      builder: (context, constraints) {
        // Measured unscaled, so the width shrinks by the text scale.
        final scale = MediaQuery.textScalerOf(context).scale(1);
        return _link(
          context,
          BullValueViewer.fitToWidth(
            value,
            context.bullType.body,
            constraints.maxWidth / scale,
          ),
        );
      },
    );
  }
}

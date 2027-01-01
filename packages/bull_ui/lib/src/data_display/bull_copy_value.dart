import 'package:material_ui/material_ui.dart';

import 'bull_value_link.dart';

/// A row value whose tap opens its details and whose long press copies it.
final class BullCopyValue extends StatelessWidget {
  final String value;
  final String copyLabel;
  final String copiedMessage;

  /// An alternative display format for the same value, not a truncation.
  final String? text;

  /// The translated row label, without the value itself.
  final String? semanticsLabel;
  final TextAlign textAlign;

  /// Draws the value at caption size, for a dense row such as a coin's.
  final bool small;

  const BullCopyValue({
    super.key,
    required this.value,
    required this.copyLabel,
    required this.copiedMessage,
    this.text,
    this.semanticsLabel,
    this.textAlign = TextAlign.start,
    this.small = false,
  });

  @override
  Widget build(BuildContext context) => BullValueLink(
    value: value,
    displayValue: text,
    small: small,
    semanticsLabel: semanticsLabel ?? '',
    sheetTitle: semanticsLabel ?? copyLabel,
    textAlign: textAlign,
    copyLabel: copyLabel,
    copiedMessage: copiedMessage,
  );
}

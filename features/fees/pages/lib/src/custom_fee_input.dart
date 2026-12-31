import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';

/// Shared numeric editor for a custom fee. The caller owns validation and commit.
class CustomFeeInput extends StatelessWidget {
  const CustomFeeInput({
    super.key,
    required this.label,
    required this.value,
    required this.unit,
    required this.onChanged,
    this.focusNode,
    this.onDone,
    this.onEditingComplete,
    this.error,
  });

  final String label;
  final String value;
  final String unit;
  final ValueChanged<String> onChanged;
  final FocusNode? focusNode;
  final ValueChanged<String>? onDone;
  final VoidCallback? onEditingComplete;
  final String? error;

  @override
  Widget build(BuildContext context) => BullInputText(
    value: value,
    label: label,
    focusNode: focusNode,
    onChanged: onChanged,
    onlyNumbers: true,
    inputFormatters: const [_DecimalCommaFormatter()],
    maxLines: 1,
    style: context.bullType.body,
    suffixText: unit,
    suffixStyle: context.bullType.body.copyWith(color: context.bull.textMuted),
    error: error,
    onDone: onDone,
    onEditingComplete: onEditingComplete,
  );
}

final class _DecimalCommaFormatter extends TextInputFormatter {
  const _DecimalCommaFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.composing.isValid && !newValue.composing.isCollapsed) {
      return newValue;
    }
    return newValue.copyWith(text: newValue.text.replaceAll(',', '.'));
  }
}

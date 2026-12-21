import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show TextInputType;

/// A resolved address editor shared by the routed payment destination and its preview.
class PaymentDestinationContent extends StatelessWidget {
  final String value;
  final String? label;
  final String? inlineLabel;
  final bool attachTop;
  final String hint;
  final bool enabled;
  final TextInputType keyboardType;
  final ValueChanged<String> onChanged;
  final String pasteLabel;
  final String scanLabel;
  final String clearLabel;
  final VoidCallback onPaste;
  final VoidCallback onScan;
  final VoidCallback onClear;
  final Widget? validAddress;
  final String? kind;
  final String? invalidKind;
  final String? error;

  const PaymentDestinationContent({
    super.key,
    required this.value,
    required this.label,
    this.inlineLabel,
    this.attachTop = false,
    required this.hint,
    required this.enabled,
    required this.keyboardType,
    required this.onChanged,
    required this.pasteLabel,
    required this.scanLabel,
    required this.clearLabel,
    required this.onPaste,
    required this.onScan,
    required this.onClear,
    this.validAddress,
    this.kind,
    this.invalidKind,
    this.error,
  });

  @override
  Widget build(BuildContext context) {
    final copy = BullUiLocalizations.of(context);
    return BullPaymentDestinationInput(
      value: value,
      label: label,
      inlineLabel:
          inlineLabel ?? (attachTop && label == null ? copy.sendTo : null),
      attachTop: attachTop,
      hint: hint,
      enabled: enabled,
      keyboardType: keyboardType,
      onChanged: onChanged,
      onCommitted: onChanged,
      pasteLabel: pasteLabel,
      scanLabel: scanLabel,
      clearLabel: clearLabel,
      onPaste: onPaste,
      onScan: onScan,
      onClear: onClear,
      validAddress: validAddress,
      kind: kind,
      error:
          error ??
          switch (invalidKind) {
            final kind? => copy.destinationExpectedType(kind),
            null => null,
          },
    );
  }
}

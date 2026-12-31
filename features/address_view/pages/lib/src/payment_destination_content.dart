import '../generated/l10n/address_view_localizations.dart'
    show AddressViewLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show TextInputType;

/// A resolved address editor shared by the routed payment destination and its preview.
class PaymentDestinationContent extends StatelessWidget {
  final String value;
  final String? label;
  final bool attachTop;
  final String hint;
  final bool enabled;
  final TextInputType keyboardType;
  final ValueChanged<String> onChanged;
  final String scanLabel;
  final String? clearLabel;
  final VoidCallback onScan;
  final bool recognised;
  final String? recognisedDisplayValue;
  final List<BullValueAction> valueActions;
  final String? kind;
  final String? error;

  const PaymentDestinationContent({
    super.key,
    required this.value,
    required this.label,
    this.attachTop = false,
    required this.hint,
    required this.enabled,
    required this.keyboardType,
    required this.onChanged,
    required this.scanLabel,
    this.clearLabel,
    required this.onScan,
    this.recognised = false,
    this.recognisedDisplayValue,
    this.valueActions = const [],
    this.kind,
    this.error,
  });

  @override
  Widget build(BuildContext context) => BullPaymentDestinationInput(
    value: value,
    label:
        label ??
        (attachTop ? AddressViewLocalizations.of(context).sendTo : null),
    attachTop: attachTop,
    hint: hint,
    enabled: enabled,
    keyboardType: keyboardType,
    onChanged: onChanged,
    onCommitted: onChanged,
    scanLabel: scanLabel,
    clearLabel: clearLabel,
    onScan: onScan,
    recognised: recognised,
    recognisedDisplayValue: recognisedDisplayValue,
    valueActions: valueActions,
    kind: kind,
    error: error,
  );
}

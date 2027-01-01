import 'fee_ui.dart';

import 'package:bull_ui/bull_ui.dart' show BullAmountText;
import 'package:fees/fees.dart';
import 'package:flutter/widgets.dart';

import 'fees_l10n.dart';

/// Value shown on the "Fee Priority" row of the exchange confirmation screens
/// (sell, pay) for the committed selection. Presets read as their tier name; a
/// custom fee reads as the value that was typed, because "Custom Fee" on its
/// own hides the only number that tells the tiers apart.
///
/// [fastestLabel] comes from the caller: each flow ships its own translated
/// "Fastest" string, while the remaining tiers have no per-flow copy and share
/// the send keys.
({String label, Widget? amount}) feeSelectionRowLabel(
  BuildContext context, {
  required FeeUi ui,
  required FeeSelection selection,
  required NetworkFee? customFee,
  required String fastestLabel,
}) => switch (selection) {
  FeeSelection.fastest => (label: fastestLabel, amount: null),
  FeeSelection.economic => (
    label: context.feeCopy.sendEconomyFee,
    amount: null,
  ),
  FeeSelection.slow => (label: context.feeCopy.feePrioritySlow, amount: null),
  FeeSelection.custom => switch (customFee) {
    RelativeFee(:final satPerKwu) => _value(
      _formattedRate(satPerKwu / 250.0),
      context.feeCopy.sendSatsPerVB,
    ),
    AbsoluteFee(:final sats) => _value(
      ui.formatSats(sats),
      context.feeCopy.sendSats,
    ),
    // Custom is selected but nothing has been typed yet — only reachable
    // while the modal is open, since dismissal rolls an empty field back.
    null => (label: context.feeCopy.sendCustomFee, amount: null),
  },
};

({String label, Widget amount}) _value(String amount, String unit) => (
  label: '$amount $unit',
  amount: BullAmountText(amount: amount, unit: unit, textAlign: TextAlign.end),
);

/// Whole rates lose the decimals: "3 sats/vB" rather than "3.00 sats/vB".
String _formattedRate(double satPerVbyte) =>
    satPerVbyte == satPerVbyte.roundToDouble()
    ? satPerVbyte.toStringAsFixed(0)
    : satPerVbyte.toStringAsFixed(2);

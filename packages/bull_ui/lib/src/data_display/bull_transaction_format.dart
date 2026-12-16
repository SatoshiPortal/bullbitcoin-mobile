import 'package:flutter/widgets.dart' show StringCharacters;

/// The display direction of an amount, independent of its formatted unit.
enum BullAmountSign { credit, debit, none }

/// Adds a display sign to an already formatted, unsigned [magnitude].
String bullSignedAmount(String magnitude, BullAmountSign sign) =>
    switch (sign) {
      BullAmountSign.credit => '+$magnitude',
      BullAmountSign.debit => '−$magnitude',
      BullAmountSign.none => magnitude,
    };

/// Shortens a reference longer than 15 graphemes without splitting a character.
String bullShortIdentifier(String value) {
  final graphemes = value.characters;
  if (graphemes.length <= 15) return value;
  return '${graphemes.take(7)}…${graphemes.takeLast(7)}';
}

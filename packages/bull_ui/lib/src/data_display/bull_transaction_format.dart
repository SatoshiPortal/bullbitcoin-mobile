import 'package:primitives/primitives.dart';

/// The display direction of an amount, independent of its formatted unit.
enum BullAmountSign { credit, debit, none }

/// Adds a display sign to an already formatted, unsigned [magnitude].
String bullSignedAmount(String magnitude, BullAmountSign sign) =>
    switch (sign) {
      BullAmountSign.credit => '+$magnitude',
      BullAmountSign.debit => '−$magnitude',
      BullAmountSign.none => magnitude,
    };

/// Shortens an ASCII identifier longer than 15 characters to its first and last seven characters.
///
/// Do not use for arbitrary Unicode text: the cut points are UTF-16 code units, not grapheme clusters.
String bullShortIdentifier(String value) =>
    StringFormatting.truncateMiddle(value, head: 7, tail: 7, placeholder: '…');

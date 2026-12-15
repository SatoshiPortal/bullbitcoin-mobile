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

/// Shortens a long identifier to its first and last seven characters.
String bullShortIdentifier(String value) =>
    StringFormatting.truncateMiddle(value, head: 7, tail: 7, placeholder: '…');

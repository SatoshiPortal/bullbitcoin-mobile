import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:intl/intl.dart';
import 'package:primitives/primitives.dart';

/// The display direction of an amount, independent of its formatted unit.
enum BullAmountSign { credit, debit, none }

/// Adds a display sign to an already formatted, unsigned [magnitude].
/// Without a locale, fixed-format presentation uses typographic signs.
String bullSignedAmount(
  String magnitude,
  BullAmountSign sign, {
  String? locale,
}) {
  if (sign == BullAmountSign.none) return magnitude;
  final symbols = locale == null
      ? null
      : NumberFormat.decimalPattern(locale).symbols;
  final prefix = sign == BullAmountSign.credit
      ? symbols?.PLUS_SIGN ?? '+'
      : symbols?.MINUS_SIGN ?? '−';
  return '$prefix$magnitude';
}

String bullSatsMagnitude(int sats, BitcoinUnit unit, String locale) {
  final format = NumberFormat.decimalPattern(locale);
  if (unit == BitcoinUnit.sats) return format.format(sats);
  format.maximumFractionDigits = BitcoinUnit.btc.decimals;
  return format.format(ConvertAmount.satsToBtc(sats));
}

/// Shortens a reference longer than 15 graphemes without splitting a character.
String bullShortIdentifier(String value) {
  final graphemes = value.characters;
  if (graphemes.length <= 15) return value;
  return '${graphemes.take(7)}…${graphemes.takeLast(7)}';
}

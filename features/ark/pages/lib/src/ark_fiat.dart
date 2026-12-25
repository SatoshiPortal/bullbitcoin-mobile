import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

/// A fiat equivalent as the host priced it: the value and its currency code.
/// The page formats it for the locale of its context and decides whether it is
/// shown as an approximation; pricing and privacy stay with the host.
class ArkFiat {
  final double value;
  final String currencyCode;

  const ArkFiat({required this.value, required this.currencyCode});

  /// The magnitude alone, such as `1,234.50`.
  String magnitude(BuildContext context) => NumberFormat(
    '#,##0.00',
    Localizations.localeOf(context).toString(),
  ).format(value);

  /// The magnitude and its currency code, `~` first when [approximate].
  String text(BuildContext context, {bool approximate = false}) {
    final text = '${magnitude(context)} $currencyCode';
    return approximate ? '~$text' : text;
  }
}

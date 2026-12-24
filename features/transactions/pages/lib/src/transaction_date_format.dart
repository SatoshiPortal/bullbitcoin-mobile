import 'package:bull_ui/bull_ui.dart' show BuildContext, bullDateLocale;
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart' show Localizations;

String bullTransactionDateTime(BuildContext context, DateTime time) {
  final locale = bullDateLocale(context);
  final local = time.toLocal();
  return Localizations.localeOf(context).languageCode == 'en'
      ? '${DateFormat.yMMMd(locale).format(local)}, ${DateFormat.jm(locale).format(local)}'
      : DateFormat.yMMMd(locale).add_jm().format(local);
}

String bullFiatMagnitude(BuildContext context, num value, String currency) =>
    NumberFormat.currency(
      locale: bullDateLocale(context),
      name: currency,
      symbol: '',
      decimalDigits: 2,
    ).format(value).trim();

String bullFiatAmount(BuildContext context, num value, String currency) =>
    switch (currency) {
      'CAD' || 'USD' => NumberFormat.currency(
        locale: bullDateLocale(context),
        name: currency,
        symbol: currency == 'CAD' ? r'C$' : r'US$',
        decimalDigits: 2,
      ).format(value),
      _ => NumberFormat.simpleCurrency(
        locale: bullDateLocale(context),
        name: currency,
        decimalDigits: 2,
      ).format(value),
    };

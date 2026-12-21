import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

/// The intl locale to format absolute dates in the app's language.
///
/// intl keys date data by language, not script: Hinglish (`hi_Latn`) would
/// fall back to Hindi's Devanagari month names. A locale with a script
/// therefore reads in English, as relative dates already do.
String bullDateLocale(BuildContext context) {
  final locale = Localizations.localeOf(context);
  if (locale.scriptCode != null) return 'en';
  return Intl.canonicalizedLocale(locale.toString());
}

String bullDateAndTime(BuildContext context, DateTime date) =>
    DateFormat.yMMMd(bullDateLocale(context)).add_jm().format(date);

String bullTimeOfDay(BuildContext context, DateTime date) =>
    DateFormat.jm(bullDateLocale(context)).format(date.toLocal());

/// The date and time of a transaction in the app's language.
///
/// English reads "Dec 16, 2026, 9:41 AM"; every other language keeps the
/// skeleton its locale gives for the same fields.
String bullTransactionDateTime(BuildContext context, DateTime time) {
  final locale = bullDateLocale(context);
  final local = time.toLocal();
  return Localizations.localeOf(context).languageCode == 'en'
      ? '${DateFormat.yMMMd(locale).format(local)}, ${DateFormat.jm(locale).format(local)}'
      : DateFormat.yMMMd(locale).add_jm().format(local);
}

/// A fiat or exchange-currency magnitude with two decimals and no symbol.
String bullFiatMagnitude(BuildContext context, num value, String currency) =>
    NumberFormat.currency(
      locale: bullDateLocale(context),
      name: currency,
      symbol: '',
      decimalDigits: 2,
    ).format(value).trim();

/// A fiat amount with its symbol, the Canadian and US dollars spelled out.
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

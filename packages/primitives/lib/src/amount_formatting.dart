import 'package:intl/intl.dart';
import 'package:primitives/src/amount_conversions.dart';
import 'package:primitives/src/bitcoin_unit.dart' show BitcoinUnit;

class FormatAmount {
  static String decimal(int value, {String? locale}) =>
      NumberFormat.decimalPattern(locale).format(value);

  /// Satoshis with the same grouping as [sats], without the unit.
  static String satsMagnitude(int value, {String? locale}) =>
      NumberFormat('#,##0', locale).format(value);

  static String sats(int satsAmount, {String? locale}) {
    final currencyFormatter = NumberFormat.currency(
      locale: locale,
      name: 'sats',
      decimalDigits: 0,
      customPattern: '#,##0 ¤',
    );
    return currencyFormatter.format(satsAmount);
  }

  /// Unsigned magnitude for a review, with no unit or trailing BTC zeros.
  ///
  /// A null visibility preference means the preferences are unavailable.
  /// Return the localized mask instead of formatting the amount in that case.
  static String reviewMagnitude(
    int sats,
    BitcoinUnit unit, {
    required String locale,
    required bool? showAmount,
    required String hiddenAmount,
  }) {
    if (showAmount != true) return hiddenAmount;
    final formatter = NumberFormat.decimalPattern(locale);
    if (unit == BitcoinUnit.sats) return formatter.format(sats.abs());
    formatter.maximumFractionDigits = BitcoinUnit.btc.decimals;
    return formatter.format(ConvertAmount.satsToBtc(sats.abs()));
  }

  /// A review's fiat equivalent, rounded to cents before currency formatting.
  ///
  /// No price or unavailable/hidden preferences means no equivalent is shown.
  /// An omitted locale uses Intl's current locale.
  static String? reviewFiat(
    int sats,
    String currencyCode, {
    required double? rate,
    String? locale,
    required bool? showAmount,
  }) {
    if (rate == null || showAmount != true) return null;
    return fiat(
      ConvertAmount.satsToFiat(sats, rate),
      currencyCode,
      locale: locale,
    );
  }

  /// A fiat equivalent as the wallet lists show it: grouped with commas, the
  /// cents dropped when they are zero, then the currency code.
  ///
  /// No positive, finite rate means no equivalent is shown.
  static String? listedFiat(
    int sats,
    String currencyCode, {
    required double? rate,
  }) {
    final amount = listedFiatMagnitude(sats, rate: rate);
    return amount == null ? null : '$amount $currencyCode';
  }

  static String? listedFiatMagnitude(int sats, {required double? rate}) {
    if (rate == null || !(rate > 0)) return null;
    final fiat = rate * ConvertAmount.satsToBtc(sats);
    if (!fiat.isFinite) return null;
    final grouped = NumberFormat(
      '#,##0.00',
      'en_US',
    ).format(double.parse(fiat.toStringAsFixed(2)));
    return grouped.endsWith('.00') ? grouped.replaceAll('.00', '') : grouped;
  }

  /// Format a fractional satoshi count for preview display (rate × vsize
  /// products etc.). Shows up to 2 decimals, drops trailing zeros, and
  /// kills IEEE 754 noise like `78.96000000000001` → `78.96`. The actual
  /// broadcast fee is always an integer sat — this is a preview format.
  static String satsApprox(num satsAmount) {
    return NumberFormat('#,##0.##').format(satsAmount);
  }

  static String btc(double btcAmount) {
    return '${btcMagnitude(btcAmount)} ${BitcoinUnit.btc.code}';
  }

  /// Bitcoin with the same precision as [btc], without the unit.
  static String btcMagnitude(double btcAmount) {
    const maxDecimals = 8;
    if (btcAmount >= 0.1 || btcAmount == 0.0) {
      // Format without trailing zero's with a maximum of 8 if the amount is
      // bigger or equal to 0.1 BTC. Also 0 should be formatted without trailing
      // zero's.
      final amountFormatter = NumberFormat('0.${'#' * maxDecimals}');
      return amountFormatter.format(btcAmount);
    } else {
      // Keep all decimal digits for lower amounts
      return NumberFormat('#,##0.00000000').format(btcAmount);
    }
  }

  /// A percentage such as a provider's rate, in the locale's number format
  /// with at most two decimals and no trailing zeros (0.25%, 0.4%, 1%).
  ///
  /// [percent] is in percent units: 0.25 means 0.25%. An unknown, negative or
  /// non-finite rate has no text.
  static String? percent(double? percent, {String? locale}) {
    if (percent == null || !percent.isFinite || percent < 0) return null;
    final format = NumberFormat.percentPattern(locale)
      ..minimumFractionDigits = 0
      ..maximumFractionDigits = 2;
    return format.format(double.parse(percent.toStringAsFixed(2)) / 100);
  }

  /// A two-decimal quote, or the magnitude of [fiat] for [currencyCode].
  static String fiatMagnitude(
    double amount, {
    String? locale,
    String? currencyCode,
  }) =>
      (currencyCode == null
              ? NumberFormat('#,##0.00', locale)
              : NumberFormat.currency(
                  locale: locale,
                  name: currencyCode,
                  customPattern: '#,##0.00',
                ))
          .format(amount);

  static String fiat(
    double fiat,
    String currencyCode, {
    bool simpleFormat = false,
    String? locale,
  }) {
    final currencyFormatter = simpleFormat
        ? NumberFormat.simpleCurrency(locale: locale, name: currencyCode)
        : NumberFormat.currency(
            locale: locale,
            name: currencyCode,
            customPattern: '#,##0.00 ¤',
          );

    return currencyFormatter.format(fiat);
  }
}

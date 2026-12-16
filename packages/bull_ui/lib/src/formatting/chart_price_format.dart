import 'package:intl/intl.dart';

/// Formats the selected price in the history chart using the active locale.
String formatChartPrice(double price) =>
    NumberFormat.currency(symbol: '', decimalDigits: 2).format(price);

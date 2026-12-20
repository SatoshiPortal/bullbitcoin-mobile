extension DateTimeExtension on DateTime {
  String toIso8601WithoutMilliseconds() => toIso8601String().substring(0, 19);
}

/// The local date used in swap restore rows and rescue details.
String swapLocalDate(DateTime timestamp, {bool includeTime = false}) {
  final date = timestamp.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  final day = '${date.year}-${two(date.month)}-${two(date.day)}';
  return includeTime ? '$day ${two(date.hour)}:${two(date.minute)}' : day;
}

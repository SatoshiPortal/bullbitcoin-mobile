/// Numeric local dates, written the same in every language.
abstract final class FormatDate {
  /// The local calendar day as `yyyy-MM-dd`.
  static String day(DateTime date) {
    final local = date.toLocal();
    return '${local.year}-${_two(local.month)}-${_two(local.day)}';
  }

  /// The local day and minute as `yyyy-MM-dd HH:mm`.
  static String dayAndMinute(DateTime date) {
    final local = date.toLocal();
    return '${day(local)} ${_two(local.hour)}:${_two(local.minute)}';
  }

  static String _two(int value) => value.toString().padLeft(2, '0');
}

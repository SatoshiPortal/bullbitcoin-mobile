import 'package:primitives/primitives.dart' show FormatDate;
import 'package:test/test.dart';

void main() {
  group('FormatDate', () {
    test('writes the local day with two-digit month and day', () {
      expect(FormatDate.day(DateTime(2026, 1, 5)), '2026-01-05');
      expect(FormatDate.day(DateTime(2026, 12, 31, 23, 59)), '2026-12-31');
    });

    test('writes the local day and minute', () {
      expect(
        FormatDate.dayAndMinute(DateTime(2026, 12, 1, 4, 5)),
        '2026-12-01 04:05',
      );
    });

    test('converts a UTC instant to local time first', () {
      final instant = DateTime.utc(2026, 12, 1, 14, 32);
      final local = instant.toLocal();
      expect(
        FormatDate.dayAndMinute(instant),
        '${local.year}-${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')} '
        '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}',
      );
    });
  });
}

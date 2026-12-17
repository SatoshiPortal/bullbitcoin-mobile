import 'package:atlas/frames/send_replacement_demo.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'replacement preview applies the relay and sub-sat display boundaries',
    () {
      for (final invalid in ['', 'oops', 'NaN', 'Infinity', '1e308']) {
        expect(SendReplacementDemo.preview(invalid), isNull);
        expect(SendReplacementDemo.warning(invalid), isNull);
      }
      expect(SendReplacementDemo.warning('0.097')?.belowFloor, isTrue);
      expect(SendReplacementDemo.warning('0.098')?.belowFloor, isFalse);
      expect(SendReplacementDemo.preview(' 0.098 '), '0.1 sat/vB');
      expect(SendReplacementDemo.warning('0.997')?.belowFloor, isFalse);
      expect(SendReplacementDemo.warning('0.998'), isNull);
    },
  );

  test('replacement demo gates the minimum bump without broadcasting', () {
    final demo = SendReplacementDemo();
    demo.edit('2.99');
    demo.previewBroadcast();
    expect(demo.error, SendReplacementDemo.minimumReplacementMessage);
    demo.edit('3.00');
    demo.previewBroadcast();
    expect(demo.error, isNull);
    demo.selectFastest();
    demo.edit('');
    demo.previewBroadcast();
    expect(demo.error, SendReplacementDemo.minimumReplacementMessage);
    demo.selectFastest();
    demo.previewBroadcast();
    expect(demo.error, isNull);
  });
}

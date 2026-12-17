import 'package:atlas/frames/send_replacement_demo.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('replacement demo renders the authored custom fee results', () {
    final demo = SendReplacementDemo();
    expect(demo.options((update) => update()).customFee.initialValue, '3');
    for (final (input, preview, belowFloor, rejection) in [
      (
        '0.05',
        '0.052 sat/vB',
        true,
        SendReplacementDemo.minimumReplacementMessage,
      ),
      (
        '0.5',
        '0.5 sat/vB',
        false,
        SendReplacementDemo.minimumReplacementMessage,
      ),
      (
        '2.5',
        '2.5 sat/vB',
        null,
        SendReplacementDemo.minimumReplacementMessage,
      ),
      ('3', '3.0 sat/vB', null, null),
    ]) {
      expect(SendReplacementDemo.preview(input), preview);
      expect(SendReplacementDemo.warning(input)?.belowFloor, belowFloor);
      demo.edit(input);
      demo.previewBroadcast();
      expect(demo.error, rejection);
    }
  });

  test('replacement demo does not infer a result for unlisted fees', () {
    final demo = SendReplacementDemo();
    for (final input in ['', '0.04', '0.06', '2.51', '3.01', 'NaN']) {
      expect(SendReplacementDemo.preview(input), isNull);
      expect(SendReplacementDemo.warning(input), isNull);
      demo.edit(input);
      demo.previewBroadcast();
      expect(demo.error, isNull);
    }
    demo.selectFastest();
    demo.previewBroadcast();
    expect(demo.error, isNull);
  });
}

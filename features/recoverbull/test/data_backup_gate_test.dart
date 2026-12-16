import 'package:bull_recoverbull/src/public/recoverbull_runtime.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a flow offers data backup only while it is available', () {
    var available = false;
    expect(whenDataBackupAvailable(() => available, 'usecase'), isNull);
    available = true;
    expect(whenDataBackupAvailable(() => available, 'usecase'), 'usecase');
    available = false;
    expect(whenDataBackupAvailable(() => available, 'usecase'), isNull);
  });

  test('nothing to offer stays nothing', () {
    expect(whenDataBackupAvailable<String>(() => true, null), isNull);
  });
}

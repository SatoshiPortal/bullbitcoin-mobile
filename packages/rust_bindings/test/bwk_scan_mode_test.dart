import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Scanning has one mode across the bridge: the continuous scanner. A one-shot
// call would bring back a second way to start a scan. Checked on the bindings
// the app ships, not a standalone build.
void main() {
  test('the BWK bindings expose scanContinuous and no one-shot scan', () {
    final packageRoot = Directory('packages/rust_bindings').existsSync()
        ? 'packages/rust_bindings'
        : '.';
    final bindings = Directory(
      '$packageRoot/lib/src/rust/third_party/dart_bwk',
    );
    expect(bindings.existsSync(), isTrue, reason: bindings.path);
    final files = bindings
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .toList();
    expect(files, isNotEmpty);
    final all = files.map((file) => file.readAsStringSync()).join('\n');
    expect(all, contains('scanContinuous('));
    expect(all, isNot(contains('scanOnce(')));
  });
}

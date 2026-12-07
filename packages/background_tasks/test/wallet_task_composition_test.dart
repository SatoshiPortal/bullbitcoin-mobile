import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('clearnet wallet setup has no Tor backend to initialize', () {
    // Native Tor is initialized at registration time, before a connection
    // reads any settings. Guard the composition boundary itself.
    final path = 'lib/src/wallet_task_setup.dart';
    final memberFile = File(path);
    final setup =
        (memberFile.existsSync()
                ? memberFile
                : File('packages/background_tasks/$path'))
            .readAsStringSync();
    expect(
      RegExp(r'TorLocator\.registerDatasources\b').allMatches(setup).length,
      0,
      reason: 'Setting up a clearnet wallet must not initialize native Tor.',
    );
    expect(setup, isNot(contains('package:bull_tor/')));
  });
}

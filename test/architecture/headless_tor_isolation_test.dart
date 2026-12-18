import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The WorkManager engine must never initialize the embedded Tor bridge.
///
/// `OnionCore` is process-wide through flutter_rust_bridge: initializing it
/// from the headless engine stops the onion library's async replies from
/// reaching the foreground engine once the headless engine is destroyed, which
/// hangs every later Tor start (measured on device, 4/4 fresh installs). The
/// package test covers `packages/background_tasks`; this one covers the
/// app-level composition the WorkManager callback actually enters, so a
/// reintroduction there fails here instead of on a phone.
void main() {
  test('the headless composition never reaches the Tor bridge', () {
    // Add a task's setup library here whenever `background_bootstrap.dart`
    // composes another headless task, so the guard follows the composition
    // instead of only the entry point.
    const entries = [
      'lib/background_entrypoint.dart',
      'lib/background_bootstrap.dart',
      'lib/background_swap_claims.dart',
      'features/ark/lib/src/ark_background_setup.dart',
      'packages/swaps/lib/src/background_swap_claims.dart',
    ];
    const markers = ['package:bull_tor/', 'TorLocator', 'OnionCore'];

    for (final path in entries) {
      final file = File(path);
      expect(
        file.existsSync(),
        isTrue,
        reason: '$path moved; update this guard with the new headless entry.',
      );

      final source = file.readAsStringSync();
      for (final marker in markers) {
        expect(
          source,
          isNot(contains(marker)),
          reason: '$path must not reach $marker from the headless engine.',
        );
      }
    }
  });
}

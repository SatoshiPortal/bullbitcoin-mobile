import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The headless engine must never reach the native Tor bridge.
///
/// `TorLocator.registerDatasources` initializes `OnionCore` at registration
/// time, in the WorkManager engine. flutter_rust_bridge then stops delivering
/// async replies of the onion library to the foreground engine once that
/// engine is destroyed, which hangs every later Tor start in the app. Guarding
/// the composition keeps the invariant at package scope instead of one call
/// site, so a future wallet task cannot reintroduce it.
void main() {
  test('no source of the headless task imports the Tor backend', () {
    final root = _packageRoot();
    final sources = Directory('${root.path}/lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .toList();

    expect(sources, isNotEmpty, reason: 'Scanned the wrong directory.');

    final offenders = [
      for (final file in sources)
        if (_reachesTorBridge(file.readAsStringSync())) file.path,
    ];

    expect(
      offenders,
      isEmpty,
      reason: 'The headless task must not initialize native Tor.',
    );
  });

  test('the package does not declare the Tor dependency', () {
    final pubspec = File('${_packageRoot().path}/pubspec.yaml');
    expect(pubspec.existsSync(), isTrue);

    expect(
      pubspec.readAsStringSync(),
      isNot(contains('bull_tor')),
      reason:
          'Without the dependency, an import of the backend cannot compile.',
    );
  });
}

bool _reachesTorBridge(String source) =>
    source.contains('package:bull_tor/') ||
    source.contains('TorLocator') ||
    source.contains('OnionCore');

Directory _packageRoot() {
  final fromRepositoryRoot = Directory('packages/background_tasks');
  return fromRepositoryRoot.existsSync()
      ? fromRepositoryRoot
      : Directory.current;
}

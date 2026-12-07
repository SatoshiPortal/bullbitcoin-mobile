import 'package:flutter_test/flutter_test.dart';

import '../tool/atlas_manifest.dart';
import '../tool/atlas_paths.dart';
import '../tool/route_table.dart';

/// Scanned once: every test below reads the same routing table.
final List<AtlasRouteEntry> _routes = scanRouteTable();

void main() {
  test('the manifest matches the routing table in both directions', () {
    final manifest = loadAtlasManifest(atlasManifestPath);
    final problems = compareRouteTable(routes: _routes, manifest: manifest);

    expect(
      problems,
      isEmpty,
      reason:
          '$atlasManifestRelativePath and the go_router table disagree:\n'
          '${problems.map((problem) => '- $problem').join('\n')}',
    );
  });

  test('the scanner expands the collection-for route loops', () {
    int generated(String marker) => _routes
        .where((route) => route.generatedBy?.contains(marker) ?? false)
        .length;

    expect(generated('arkHostPaths'), 12);
    expect(generated('QrImportDevice.values'), 6);
    expect(generated('LedgerRoute'), 3);
    expect(generated('BitBoxRoute'), 3);
    expect(generated('_paths.entries'), 10);
  });

  test('the scanner reads the app roots only, never packages/', () {
    expect(routeRoots, ['lib', 'features']);
    for (final route in _routes) {
      expect(
        route.source.startsWith('lib/') || route.source.startsWith('features/'),
        isTrue,
        reason: '${route.source} is outside the app roots',
      );
    }

    // The atlas package is going to declare routes of its own; none of them
    // may ever be mistaken for an app route.
    final manifest = loadAtlasManifest(atlasManifestPath);
    for (final entry in manifest.entries) {
      expect(
        entry.source.startsWith('packages/'),
        isFalse,
        reason: '${entry.id} points into packages/: ${entry.source}',
      );
    }
  });
}

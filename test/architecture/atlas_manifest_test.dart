import 'package:flutter_test/flutter_test.dart';

import '../../tools/atlas/atlas_manifest.dart';
import '../../tools/atlas/route_table.dart';

/// Scanned once: every test below reads the same routing table.
final List<AtlasRouteEntry> _routes = scanRouteTable();

void main() {
  test('atlas/manifest.yaml matches the routing table in both directions', () {
    final manifest = loadAtlasManifest('atlas/manifest.yaml');
    final problems = compareRouteTable(routes: _routes, manifest: manifest);

    expect(
      problems,
      isEmpty,
      reason:
          'atlas/manifest.yaml and the go_router table disagree:\n'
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
}

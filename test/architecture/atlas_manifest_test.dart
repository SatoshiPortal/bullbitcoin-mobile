import 'package:flutter_test/flutter_test.dart';

import '../../tools/atlas/atlas_manifest.dart';
import '../../tools/atlas/route_table.dart';

/// Scanned once: every test below reads the same routing table.
final List<AtlasRouteEntry> _routes = scanRouteTable();

AtlasRouteEntry _route(
  String name,
  String path, {
  String kind = 'route',
  String source = 'lib/routes.dart:1',
}) => AtlasRouteEntry(kind: kind, name: name, path: path, source: source);

AtlasManifestEntry _record(
  String id,
  String name,
  String path, {
  String flow = 'settings',
  String kind = 'route',
  String status = 'covered',
  String? note,
}) => AtlasManifestEntry(
  id: id,
  flow: flow,
  title: id,
  kind: kind,
  name: name,
  path: path,
  source: 'lib/routes.dart:1',
  status: status,
  note: note,
);

List<String> _problems(
  List<AtlasRouteEntry> routes,
  List<AtlasManifestEntry> entries,
) => compareRouteTable(routes: routes, manifest: AtlasManifest(entries));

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
    // These counts follow the code: adding a QR import device, an Ark host
    // path, a Ledger/BitBox route or an entry in the Ark `_paths` map changes
    // them, and that is expected — update the number here with the route.
    int generated(String marker) => _routes
        .where((route) => route.generatedBy?.contains(marker) ?? false)
        .length;

    expect(generated('arkHostPaths'), 12);
    expect(generated('QrImportDevice.values'), 6);
    expect(generated('LedgerRoute'), 3);
    expect(generated('BitBoxRoute'), 3);
    expect(generated('_paths.entries'), 10);
  });

  group('the comparison', () {
    test('reports a record whose kind disagrees with the constructor', () {
      final problems = _problems(
        [_route('a', '/a', kind: 'redirect_only')],
        [_record('a', 'a', '/a')],
      );

      expect(problems, hasLength(2));
      expect(problems.first, contains('declares kind `route`'));
      expect(problems.last, contains('without an atlas/manifest.yaml record'));
    });

    test('reports two records for one routing-table entry', () {
      final problems = _problems(
        [_route('a', '/a')],
        [_record('a-one', 'a', '/a'), _record('a-two', 'a', '/a')],
      );

      expect(problems, hasLength(1));
      expect(problems.single, contains('for the same routing-table entry'));
    });

    test('reports a nested path recorded under an unknown parent', () {
      final problems = _problems(
        [_route('logs', 'logs')],
        [_record('logs', 'logs', '/reports/logs')],
      );

      expect(problems, hasLength(2));
      expect(problems.first, contains('has no routing-table constructor'));
    });

    test('accepts a nested path whose parent chain is declared', () {
      final problems = _problems(
        [
          _route('settings', '/settings'),
          _route('backupSettings', 'backup-settings'),
          _route('backupOptions', 'backup-options'),
        ],
        [
          _record('settings', 'settings', '/settings'),
          _record(
            'backup-settings',
            'backupSettings',
            '/settings/backup-settings',
          ),
          _record(
            'backup-options',
            'backupOptions',
            '/settings/backup-settings/backup-options',
          ),
        ],
      );

      expect(problems, isEmpty);
    });
  });
}

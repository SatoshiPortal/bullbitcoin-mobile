import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../tool/atlas_manifest.dart';
import '../tool/atlas_paths.dart';
import '../tool/route_table.dart';

/// Scanned once: every test below reads the same routing table.
final List<AtlasRouteEntry> _routes = scanRouteTable();

AtlasRouteEntry _route(String name, String path, {String kind = 'route'}) =>
    AtlasRouteEntry(
      kind: kind,
      name: name,
      path: path,
      source: 'lib/routes.dart:1',
    );

AtlasManifestEntry _record(String id, String name, String path) =>
    AtlasManifestEntry(
      id: id,
      flow: 'settings',
      title: id,
      kind: 'route',
      name: name,
      path: path,
      source: 'lib/routes.dart:1',
      status: 'covered',
      note: null,
    );

List<String> _problems(
  List<AtlasRouteEntry> routes,
  List<AtlasManifestEntry> entries,
) => compareRouteTable(routes: routes, manifest: AtlasManifest(entries));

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
    // These counts follow the route declarations expanded by the scanner.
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

  group('the comparison', () {
    test('reports a record whose kind disagrees with the constructor', () {
      final problems = _problems(
        [_route('a', '/a', kind: 'redirect_only')],
        [_record('a', 'a', '/a')],
      );

      expect(problems, hasLength(2));
      expect(problems.first, contains('declares kind `route`'));
      expect(
        problems.last,
        contains('without an $atlasManifestRelativePath record'),
      );
    });

    test('does not match a shell to a route record', () {
      final problems = _problems(
        [_route('a', '/a', kind: 'shell')],
        [_record('a', 'a', '/a')],
      );

      expect(problems, hasLength(2));
      expect(problems.first, contains('has no routing-table constructor'));
      expect(problems.last, contains('ShellRoute without'));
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

  group('the resolver', () {
    List<AtlasRouteEntry> scan(String source) {
      final directory = Directory.systemTemp.createTempSync('atlas_scan');
      addTearDown(() => directory.deleteSync(recursive: true));
      File(p.join(directory.path, 'lib', 'routes.dart'))
        ..createSync(recursive: true)
        ..writeAsStringSync(source);
      return scanRouteTable(rootDirectory: directory.path);
    }

    test('refuses an argument that is a function parameter', () {
      expect(
        () => scan('''
import 'package:go_router/go_router.dart';

GoRoute build(String path) => GoRoute(path: path);
'''),
        throwsA(
          isA<AtlasRouteException>().having(
            (error) => error.message,
            'message',
            contains('is a function parameter in scope'),
          ),
        ),
      );
    });

    test('refuses an argument that is a local variable', () {
      expect(
        () => scan('''
import 'package:go_router/go_router.dart';

GoRoute build() {
  const path = '/local';
  return GoRoute(path: path);
}
'''),
        throwsA(
          isA<AtlasRouteException>().having(
            (error) => error.message,
            'message',
            contains('is a local variable in scope'),
          ),
        ),
      );
    });

    test('reads an enum field through its constructor position', () {
      // Field declaration order differs from constructor parameter order.
      final routes = scan('''
import 'package:go_router/go_router.dart';

enum Step {
  first('/a', 'a');

  final String name;
  final String path;

  const Step(this.path, this.name);
}

List<GoRoute> build() => [
  for (final step in Step.values)
    GoRoute(name: step.name, path: step.path),
];
''');

      expect(routes, hasLength(1));
      expect(routes.single.name, 'first');
      expect(routes.single.path, '/a');
    });
  });
}

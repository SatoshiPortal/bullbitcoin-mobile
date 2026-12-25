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

AtlasManifestEntry _record(
  String id,
  String name,
  String path, {
  String kind = 'route',
  String status = 'covered',
  String? primaryChild,
}) => AtlasManifestEntry(
  id: id,
  flow: 'settings',
  title: id,
  kind: kind,
  name: name,
  path: path,
  source: 'lib/routes.dart:1',
  status: status,
  primaryChild: primaryChild,
);

AtlasRouteEntry _shellAt(String source) =>
    AtlasRouteEntry(kind: 'shell', name: null, path: null, source: source);

AtlasManifestEntry _shell(
  String id,
  String source, {
  String status = 'shell',
  String? primaryChild = 'a',
}) => AtlasManifestEntry(
  id: id,
  flow: 'shell',
  title: id,
  kind: 'shell',
  name: null,
  path: null,
  source: source,
  status: status,
  primaryChild: primaryChild,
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

  test('every manifest `source` still cites the constructor it describes', () {
    final manifest = loadAtlasManifest(atlasManifestPath);
    final report = compareManifestSources(routes: _routes, manifest: manifest);

    expect(
      report.problems,
      isEmpty,
      reason:
          '$atlasManifestRelativePath cites files that no longer declare their '
          'records:\n'
          '${report.problems.map((problem) => '- $problem').join('\n')}',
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
    const source = 'lib/routes.dart:2';

    test('accepts a pathless shell with a covered representative screen', () {
      final problems = _problems(
        [_route('a', '/a'), _shellAt(source)],
        [_record('a', 'a', '/a'), _shell('container', source)],
      );

      expect(problems, isEmpty);
    });

    test('distinguishes shell status from screen coverage', () {
      final problems = _problems(
        [_route('a', '/a'), _route('b', '/b'), _shellAt(source)],
        [
          _record('a', 'a', '/a'),
          _record('b', 'b', '/b', status: 'shell', primaryChild: 'a'),
          _shell('container', source, status: 'placeholder'),
        ],
      );

      expect(problems, hasLength(3));
      expect(problems[0], contains('cannot use `status: shell`'));
      expect(problems[1], contains('cannot set `primaryChild`'));
      expect(problems[2], contains('use `status: shell`'));
    });

    test(
      'rejects non-screen references and missing representative screens',
      () {
        for (final entry in [
          _shell('container', source, primaryChild: null),
          _shell('container', source, primaryChild: 'unknown'),
          _shell('container', source, primaryChild: 'container'),
          _shell('container', source, primaryChild: 'not-yet-framed'),
          _shell('container', source, primaryChild: 'redirect'),
        ]) {
          final problems = _problems(
            [
              _route('b', '/b'),
              _route('c', '/c', kind: 'redirect_only'),
              _shellAt(source),
            ],
            [
              _record('not-yet-framed', 'b', '/b', status: 'placeholder'),
              _record('redirect', 'c', '/c', kind: 'redirect_only'),
              entry,
            ],
          );

          expect(problems, hasLength(1), reason: '${entry.primaryChild}');
          expect(problems.single, contains('to the ID of a covered screen'));
        }
      },
    );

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

  group('the source check', () {
    late Directory root;

    setUp(() {
      root = Directory.systemTemp.createTempSync('atlas_sources');
      addTearDown(() => root.deleteSync(recursive: true));
    });

    void write(String relative, String contents) {
      File(p.join(root.path, relative))
        ..createSync(recursive: true)
        ..writeAsStringSync(contents);
    }

    AtlasSourceReport check(
      List<AtlasRouteEntry> routes,
      List<AtlasManifestEntry> entries,
    ) => compareManifestSources(
      routes: routes,
      manifest: AtlasManifest(entries),
      rootDirectory: root.path,
    );

    AtlasRouteEntry route(
      String name,
      String path,
      String source, {
      String kind = 'route',
    }) => AtlasRouteEntry(kind: kind, name: name, path: path, source: source);

    AtlasManifestEntry record(
      String id,
      String name,
      String path,
      String source, {
      String kind = 'route',
    }) => AtlasManifestEntry(
      id: id,
      flow: 'settings',
      title: id,
      kind: kind,
      name: name,
      path: path,
      source: source,
      status: 'covered',
      note: null,
    );

    final shellAt = _shellAt;
    final shell = _shell;

    const twoRoutes = '''
import 'package:go_router/go_router.dart';

GoRoute first() => GoRoute(name: 'a', path: '/a');

GoRoute second() => GoRoute(name: 'b', path: '/b');
''';

    const twoShells = '''
import 'package:go_router/go_router.dart';

ShellRoute root() => ShellRoute(builder: (context, state, child) => child);

ShellRoute tabs() => ShellRoute(builder: (context, state, child) => child);
''';

    test('accepts a record whose file and line hold its constructor', () {
      write('lib/routes.dart', twoRoutes);

      final report = check(
        [
          route('a', '/a', 'lib/routes.dart:3'),
          route('b', '/b', 'lib/routes.dart:5'),
        ],
        [
          record('a', 'a', '/a', 'lib/routes.dart:3'),
          record('b', 'b', '/b', 'lib/routes.dart:5'),
        ],
      );

      expect(report.problems, isEmpty);
      expect(report.warnings, isEmpty);
    });

    test('accepts a shifted line and warns about the current one', () {
      write('lib/routes.dart', twoRoutes);

      final report = check(
        [
          route('a', '/a', 'lib/routes.dart:3'),
          route('b', '/b', 'lib/routes.dart:5'),
        ],
        [record('b', 'b', '/b', 'lib/routes.dart:4')],
      );

      expect(report.problems, isEmpty);
      expect(report.warnings, hasLength(1));
      expect(report.warnings.single, contains('cites `lib/routes.dart:4`'));
      expect(report.warnings.single, contains('is now at `lib/routes.dart:5`'));
      expect(report.warnings.single, contains('advisory'));
    });

    test('reports a file that no longer exists', () {
      final report = check(
        [route('a', '/a', 'lib/routes.dart:3')],
        [record('a', 'a', '/a', 'lib/gone.dart:3')],
      );

      expect(report.problems, hasLength(1));
      expect(report.problems.single, contains('whose file no longer exists'));
      expect(report.warnings, isEmpty);
    });

    test('reports a route that moved to another file', () {
      // The cited file still exists and still declares routes; the record's own
      // constructor lives in another one.
      write('lib/old.dart', twoRoutes);
      write('lib/new.dart', twoRoutes);

      final report = check(
        [
          route('a', '/a', 'lib/old.dart:5'),
          route('b', '/b', 'lib/new.dart:3'),
        ],
        [record('b', 'b', '/b', 'lib/old.dart:5')],
      );

      expect(report.problems, hasLength(1));
      expect(report.problems.single, contains('does not declare this record'));
      expect(report.problems.single, contains('`lib/new.dart:3`'));
      expect(report.warnings, isEmpty);
    });

    test('accepts shells cited in file order', () {
      write('lib/router.dart', twoShells);

      final report = check(
        [shellAt('lib/router.dart:3'), shellAt('lib/router.dart:5')],
        [
          shell('root', 'lib/router.dart:3'),
          shell('tabs', 'lib/router.dart:5'),
        ],
      );

      expect(report.problems, isEmpty);
      expect(report.warnings, isEmpty);
    });

    test('orders two shells by line across a digit boundary', () {
      write('lib/router.dart', twoShells);
      final routes = [
        shellAt('lib/router.dart:99'),
        shellAt('lib/router.dart:111'),
      ];
      final entries = [
        shell('root', 'lib/router.dart:99'),
        shell('tabs', 'lib/router.dart:111'),
      ];

      expect(
        _problems(
          [_route('a', '/a'), ...routes],
          [_record('a', 'a', '/a'), ...entries],
        ),
        isEmpty,
        reason: 'numeric order: `:99` precedes `:111`',
      );
      final report = check(routes, entries);
      expect(report.problems, isEmpty);
      expect(report.warnings, isEmpty);
    });

    test('stays silent on sources when shells are in string-sort order', () {
      // The order a lexicographic check demands, `:111` before `:99`: the order
      // check reports it, but no record cites another shell's line, so the
      // source check must stay silent instead of advising a swap.
      write('lib/router.dart', twoShells);
      final routes = [
        shellAt('lib/router.dart:99'),
        shellAt('lib/router.dart:111'),
      ];
      final entries = [
        shell('tabs', 'lib/router.dart:111'),
        shell('root', 'lib/router.dart:99'),
      ];

      final problems = _problems(
        [_route('a', '/a'), ...routes],
        [_record('a', 'a', '/a'), ...entries],
      );
      expect(problems, hasLength(1));
      expect(problems.single, contains('must be ordered by flow then path'));

      final report = check(routes, entries);
      expect(report.problems, isEmpty);
      expect(report.warnings, isEmpty);
    });

    test('does not give two records the same shell', () {
      // Pointers `:99, :111` with the shells moved to `:111, :123`: the first
      // record must not be sent to the line the second one cites, which would
      // leave both records pointing at `:111` and make one of them wrong.
      write('lib/router.dart', twoShells);
      final routes = [
        shellAt('lib/router.dart:111'),
        shellAt('lib/router.dart:123'),
      ];
      final entries = [
        shell('root', 'lib/router.dart:99'),
        shell('tabs', 'lib/router.dart:111'),
      ];

      final report = check(routes, entries);

      expect(report.problems, isEmpty);
      expect(report.warnings, hasLength(1));
      expect(
        report.warnings.single,
        contains('is now at `lib/router.dart:123`'),
      );
    });

    test('names the right kind in another file despite the kind mismatch', () {
      // The cited file declares this name and path under another kind, but a
      // constructor of the record's own kind lives elsewhere: suppressing the
      // source problem entirely would hide the one useful pointer.
      write('lib/old.dart', twoRoutes);
      write('lib/new.dart', twoRoutes);
      final routes = [
        route('a', '/a', 'lib/old.dart:3'),
        route('b', '/b', 'lib/old.dart:5'),
        route('b', '/b', 'lib/new.dart:3', kind: 'redirect_only'),
      ];
      final entries = [
        record('b', 'b', '/b', 'lib/old.dart:5', kind: 'redirect_only'),
      ];

      final report = check(routes, entries);

      expect(report.problems, hasLength(1));
      expect(report.problems.single, contains('does not declare this record'));
      expect(report.problems.single, contains('It is at `lib/new.dart:3`'));
      expect(report.warnings, isEmpty);
    });

    test('stays silent when only the cited kind is wrong', () {
      write('lib/routes.dart', twoRoutes);
      final routes = [route('a', '/a', 'lib/routes.dart:3')];
      final entries = [
        record('a', 'a', '/a', 'lib/routes.dart:3', kind: 'redirect_only'),
      ];

      final problems = compareRouteTable(
        routes: routes,
        manifest: AtlasManifest(entries),
      );
      expect(problems.first, contains('declares kind `redirect_only`'));

      final report = check(routes, entries);
      expect(report.problems, isEmpty);
      expect(report.warnings, isEmpty);
    });

    test('accepts a shifted shell line and warns about the current one', () {
      write('lib/router.dart', twoShells);

      final report = check(
        [shellAt('lib/router.dart:3'), shellAt('lib/router.dart:5')],
        [
          shell('root', 'lib/router.dart:4'),
          shell('tabs', 'lib/router.dart:6'),
        ],
      );

      expect(report.problems, isEmpty);
      expect(report.warnings, hasLength(2));
      expect(report.warnings.first, contains('is now at `lib/router.dart:3`'));
      expect(report.warnings.last, contains('is now at `lib/router.dart:5`'));
    });

    test('reports a shell whose file declares no ShellRoute', () {
      write('lib/router.dart', twoRoutes);

      final report = check(
        [route('a', '/a', 'lib/router.dart:3')],
        [shell('root', 'lib/router.dart:3')],
      );

      expect(report.problems, hasLength(1));
      expect(report.problems.single, contains('holds 0 ShellRoutes'));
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

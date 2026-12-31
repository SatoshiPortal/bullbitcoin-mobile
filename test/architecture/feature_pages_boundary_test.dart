import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'workspace_sources.dart';

/// Reviewed direct dependencies between visual members, not runtime features.
const kAllowedCrossPagesEdges = <String, Set<String>>{
  'ark_pages': {
    'bitcoin_price_pages',
    'overview_pages',
    'receive_pages',
    'send_pages',
    'transactions_pages',
  },
  'backup_metadata_pages': {'transactions_pages'},
  'coins_pages': {'overview_pages'},
  'exchange_pages': {'overview_pages'},
  'silent_pages': {'coins_pages', 'overview_pages', 'transactions_pages'},
  'wallet_import_pages': {'scanning_pages'},
};

const _foundations = {
  'flutter',
  'flutter_localizations',
  'intl',
  'material_ui',
  'cupertino_ui',
  'bull_ui',
  'primitives',
};
const _devFoundations = {'flutter_test', 'lints', 'flutter_lints', 'meta'};
const _excludedSdkLibraries = {'ffi', 'io', 'mirrors', 'isolate'};
const _viewerPaths = {'packages/atlas', 'packages/bull_ui_catalogue'};

Iterable<String> _declared(Map<Object?, Object?> pubspec, String section) =>
    (pubspec[section] as Map?)?.keys.cast<String>() ?? const [];

String _pagesName(String directory) {
  final owner = featurePagesPath.firstMatch(directory)?.group(1) ?? '';
  return '${owner.replaceFirst(RegExp(r'^bull_'), '')}_pages';
}

Set<String> _pageDirectories(Directory features, Set<String> workspace) => {
  ...workspace.where(featurePagesPath.hasMatch),
  for (final owner in features.listSync().whereType<Directory>())
    if (_hasFiles(Directory(p.join(owner.path, 'pages'))))
      'features/${p.basename(owner.path)}/pages',
};

bool _hasFiles(Directory directory) =>
    directory.existsSync() &&
    directory
        .listSync(recursive: true, followLinks: false)
        .any((entry) => entry is! Directory);

Map<String, File> _dartFiles(String directory) {
  final root = Directory(directory);
  return {
    if (root.existsSync())
      for (final file in root.listSync(recursive: true, followLinks: false))
        if (file is File && file.path.endsWith('.dart'))
          p.posix.relative(file.path, from: directory): file,
  };
}

Map<Object?, Object?>? _pagesPubspec(Directory directory) {
  final file = File(p.join(directory.path, 'pubspec.yaml'));
  if (!file.existsSync()) return null;
  try {
    final manifest = loadYaml(file.readAsStringSync());
    return manifest is YamlMap ? manifest : null;
  } on YamlException {
    return null;
  }
}

Set<String> _visualEdges(
  Map<Object?, Object?> pubspec,
  Set<String> sections,
) => {
  for (final section in sections)
    for (final dependency in _declared(pubspec, section))
      if (dependency == 'bull_ui' || dependency.endsWith('_pages')) dependency,
};

Iterable<String> _memberErrors(
  String directory,
  Map<Object?, Object?>? pubspec,
  Set<String> workspace,
  Set<String> libraries,
  Map<String, Set<String>> edges,
) sync* {
  final name = _pagesName(directory);
  if (!workspace.contains(directory)) yield '$directory is not in workspace:';
  if (pubspec == null) {
    yield '$directory is missing a valid pubspec.yaml';
    return;
  }
  if (pubspec['name'] != name) yield '$directory must be named $name';
  if (pubspec['resolution'] != 'workspace') {
    yield '$directory must declare resolution: workspace';
  }
  if (pubspec.containsKey('dependency_overrides')) {
    yield '$directory must not declare dependency_overrides';
  }
  if ((pubspec['flutter'] as Map?)?.containsKey('plugin') ?? false) {
    yield '$directory must not declare a Flutter plugin';
  }
  if (!libraries.contains('$name.dart')) {
    yield '$directory is missing lib/$name.dart';
  }
  for (final library in libraries) {
    if (library == '$name.dart' ||
        library.startsWith('src/') ||
        library.startsWith('generated/')) {
      continue;
    }
    yield '$directory has a file outside its barrel, src/, or generated/: $library';
  }
  for (final dependency in _declared(pubspec, 'dependencies')) {
    if (!_foundations.contains(dependency) &&
        !(edges[name]?.contains(dependency) ?? false)) {
      yield '$name has an unapproved dependency on $dependency';
    }
  }
  for (final dependency in _declared(pubspec, 'dev_dependencies')) {
    if (!_devFoundations.contains(dependency)) {
      yield '$name has an unapproved dev_dependency on $dependency';
    }
  }
}

bool _allowedUri(
  String name,
  String file,
  String text,
  Set<String> dependencies,
  Map<String, Set<String>> edges,
) {
  final inTest = file.startsWith('test/');
  final uri = Uri.tryParse(text);
  if (uri == null ||
      uri.hasAuthority ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.pathSegments.any(
        (part) => part.contains('/') || part.contains(r'\'),
      )) {
    return false;
  }
  if (uri.scheme == 'dart') {
    // Host-side tests can read fixtures without adding I/O to the visual member.
    if (inTest && uri.path == 'io') return true;
    return !_excludedSdkLibraries.contains(uri.path);
  }
  if (uri.scheme == 'package' && uri.pathSegments.length > 1) {
    final package = uri.pathSegments.first;
    final library = p.posix.normalize(uri.pathSegments.skip(1).join('/'));
    if (library == '..' || library.startsWith('../') || library == '.') {
      return false;
    }
    if (package == name) return true;
    if (!dependencies.contains(package)) return false;
    if (package == 'bull_ui') {
      return text == 'package:bull_ui/bull_ui.dart' ||
          (inTest && text == 'package:bull_ui/testing.dart');
    }
    if (package == 'flutter_test') return inTest;
    if (_foundations.contains(package)) return true;
    return (edges[name]?.contains(package) ?? false) &&
        text == 'package:$package/$package.dart';
  }
  if (uri.hasScheme || uri.path.startsWith('/') || uri.path.isEmpty) {
    return false;
  }
  // Keep relative directives inside their respective lib/ or test/ tree.
  var depth = p.posix.split(file).length - 2;
  for (final part in uri.pathSegments) {
    if (part == '..') {
      if (--depth < 0) return false;
    } else if (part.isNotEmpty && part != '.') {
      depth++;
    }
  }
  return depth > 0;
}

Iterable<String> _directiveErrors(
  String directory,
  String file,
  String source,
  Set<String> dependencies,
  Map<String, Set<String>> edges,
) sync* {
  final name = _pagesName(directory);
  final path = '$directory/$file';
  final unit = parseString(content: source, path: path).unit;
  for (final directive in unit.directives) {
    for (final uri in directiveUris(directive)) {
      if (!_allowedUri(name, file, uri, dependencies, edges)) {
        yield '$path has an unapproved directive URI: $uri';
      }
    }
  }
}

/// Kahn's algorithm, including vertices with only incoming edges.
Set<String> _blockedByCycle(Map<String, Set<String>> graph) {
  final incoming = {
    for (final node in {...graph.keys, ...graph.values.expand((v) => v)})
      node: 0,
  };
  for (final target in graph.values.expand((v) => v)) {
    incoming.update(target, (count) => count + 1);
  }
  final ready = [
    for (final entry in incoming.entries)
      if (entry.value == 0) entry.key,
  ];
  while (ready.isNotEmpty) {
    final node = ready.removeLast();
    incoming.remove(node);
    for (final target in graph[node] ?? const <String>{}) {
      if (incoming.update(target, (count) => count - 1) == 0) ready.add(target);
    }
  }
  return incoming.keys.toSet();
}

void main() {
  test('legacy page locations stay retired', () {
    for (final path in [
      'packages/bull_ui/lib/pages',
      'packages/bull_ui/lib/pages.dart',
    ]) {
      expect(
        FileSystemEntity.typeSync(path, followLinks: false),
        FileSystemEntityType.notFound,
        reason: path,
      );
    }
    expect(File('packages/bull_pages/pubspec.yaml').existsSync(), isFalse);
  });

  test('reviewed cross-pages edges are used by production sources', () {
    final members = workspaceMembers();
    final used = <String, Set<String>>{};
    for (final entry in members.entries) {
      final owner = entry.key;
      if (!featurePagesPath.hasMatch(entry.value)) continue;
      final lib = Directory('${entry.value}/lib');
      for (final file in lib.listSync(recursive: true).whereType<File>()) {
        if (!file.path.endsWith('.dart') || file.path.contains('/generated/')) {
          continue;
        }
        final unit = parseString(
          content: file.readAsStringSync(),
          path: file.path,
        ).unit;
        for (final directive in unit.directives) {
          for (final value in directiveUris(directive)) {
            final uri = Uri.tryParse(value);
            if (uri == null || uri.scheme != 'package') continue;
            final target = uri.pathSegments.firstOrNull;
            if (target != null &&
                target != owner &&
                target.endsWith('_pages')) {
              (used[owner] ??= {}).add(target);
            }
          }
        }
      }
    }
    expect(used, kAllowedCrossPagesEdges);
  });

  test(
    'visual members only use approved direct dependencies and public APIs',
    () {
      final workspace = (readPubspec('.')['workspace'] as List)
          .cast<String>()
          .toSet();
      final directories = _pageDirectories(Directory('features'), workspace);
      final known = directories.map(_pagesName).toSet();
      final errors = <String>[];
      const sections = {'dependencies', 'dev_dependencies'};
      final graph = {
        'bull_ui': _visualEdges(readPubspec('packages/bull_ui'), sections),
      };
      final runtimeGraph = <String, Set<String>>{};
      for (final directory in directories) {
        final pubspec = _pagesPubspec(Directory(directory));
        final libraries = _dartFiles('$directory/lib');
        final name = _pagesName(directory);
        errors.addAll(
          _memberErrors(
            directory,
            pubspec,
            workspace,
            libraries.keys.toSet(),
            kAllowedCrossPagesEdges,
          ),
        );
        if (pubspec == null) continue;
        final dependencies = _declared(pubspec, 'dependencies').toSet();
        runtimeGraph[name] = dependencies.intersection(known);
        graph[name] = _visualEdges(pubspec, sections);
        for (final section in ['lib', 'test']) {
          final inTest = section == 'test';
          final sources = inTest ? _dartFiles('$directory/test') : libraries;
          final allowedDependencies = {
            ...dependencies,
            if (inTest)
              ..._declared(
                pubspec,
                'dev_dependencies',
              ).where((dependency) => dependency == 'flutter_test'),
          };
          for (final entry in sources.entries) {
            errors.addAll(
              _directiveErrors(
                directory,
                '$section/${entry.key}',
                entry.value.readAsStringSync(),
                allowedDependencies,
                kAllowedCrossPagesEdges,
              ),
            );
          }
        }
        if (File('$directory/l10n.yaml').existsSync() &&
            File('${p.dirname(directory)}/l10n.yaml').existsSync()) {
          errors.add('$directory and its runtime both declare l10n.yaml');
        }
      }
      final cycle = _blockedByCycle(graph);
      if (cycle.isNotEmpty) {
        errors.add('Declared pages dependency cycle: ${cycle.join(', ')}');
      }
      expect(errors, isEmpty, reason: errors.join('\n'));
      expect(
        _blockedByCycle(kAllowedCrossPagesEdges),
        isEmpty,
        reason: 'Reviewed pages dependency cycle',
      );
      for (final entry in kAllowedCrossPagesEdges.entries) {
        expect(
          runtimeGraph[entry.key],
          entry.value,
          reason: 'Keep reviewed edges in sync with ${entry.key}',
        );
      }
    },
  );

  test(
    'production packages never declare pages dependencies, even for tests',
    () {
      final members = (readPubspec('.')['workspace'] as List).cast<String>();
      final errors = <String>[];
      for (final path in members.where(
        (path) => path.startsWith('packages/'),
      )) {
        if (_viewerPaths.contains(path)) continue;
        final pubspec = readPubspec(path);
        for (final section in [
          'dependencies',
          'dev_dependencies',
          'dependency_overrides',
        ]) {
          for (final name in _declared(
            pubspec,
            section,
          ).where((name) => name.endsWith('_pages'))) {
            errors.add('$path $section -> $name');
          }
        }
      }
      expect(errors, isEmpty, reason: errors.join('\n'));
    },
  );

  test(
    'rejects runtime, SDK, kit internals and unreviewed cross-pages directives',
    () {
      const source = '''
import 'package:receive/receive.dart';
import 'dart:io';
export 'package:bull_ui/bull_ui.dart' if (dart.library.io) 'package:bull_ui/src/widget.dart';
import 'package:bull_ui/pages.dart';
import 'package:coins_pages/coins_pages.dart';
part '../../lib/src/escape.dart';
''';
      expect(
        _directiveErrors(
          'features/receive/pages',
          'lib/src/page.dart',
          source,
          {'bull_ui', 'coins_pages'},
          {},
        ),
        unorderedEquals([
          for (final uri in [
            'package:receive/receive.dart',
            'dart:io',
            'package:bull_ui/src/widget.dart',
            'package:bull_ui/pages.dart',
            'package:coins_pages/coins_pages.dart',
            '../../lib/src/escape.dart',
          ])
            endsWith(uri),
        ]),
      );
      expect(
        _directiveErrors(
          'features/receive/pages',
          'lib/src/page.dart',
          '''
export 'package:coins_pages/coins_pages.dart';
import 'package:bull_ui/bull_ui.dart';
import '../generated/localizations.dart';
''',
          {'bull_ui', 'coins_pages'},
          {
            'receive_pages': {'coins_pages'},
          },
        ),
        isEmpty,
      );
      expect(
        _directiveErrors(
          'features/receive/pages',
          'lib/src/page.dart',
          "part of '../../runtime.dart';",
          {},
          {},
        ),
        [endsWith('../../runtime.dart')],
      );
    },
  );

  test('pages tests keep the visual member boundary', () {
    const directory = 'features/foo/pages';
    const file = 'test/foo_test.dart';
    const rejected = [
      'package:bull_ui/app_theme.dart',
      'package:bull_ui/src/theme/bull_theme.dart',
      'package:bull_ui/pages.dart',
      'package:bull_ui/pages/legacy.dart',
      'package:foo/foo.dart',
      'package:url_launcher/url_launcher.dart',
      'package:secrets/secrets.dart',
      'package:novlang/novlang.dart',
      'package:atlas/atlas.dart',
      'package:bull_ui_catalogue/bull_ui_catalogue.dart',
      '../../lib/runtime.dart',
    ];
    const testOnly = [
      'dart:io',
      'package:flutter_test/flutter_test.dart',
      'package:bull_ui/testing.dart',
    ];
    const dependencies = {
      'bull_ui',
      'flutter_test',
      'foo',
      'url_launcher',
      'secrets',
      'novlang',
      'atlas',
      'bull_ui_catalogue',
    };
    expect(
      _directiveErrors(
        directory,
        file,
        [
          for (final uri in [
            ...rejected,
            ...testOnly,
            'package:bull_ui/bull_ui.dart',
            'package:foo_pages/foo_pages.dart',
            'test_fixture.dart',
          ])
            "import '$uri';",
        ].join('\n'),
        dependencies,
        {},
      ),
      unorderedEquals([
        for (final uri in rejected)
          '$directory/$file has an unapproved directive URI: $uri',
      ]),
    );
    expect(
      _directiveErrors(
        directory,
        'lib/foo_pages.dart',
        [for (final uri in testOnly) "import '$uri';"].join('\n'),
        dependencies,
        {},
      ),
      unorderedEquals([for (final uri in testOnly) endsWith(uri)]),
    );
  });

  test('rejects a cycle, not an acyclic chain', () {
    expect(
      _blockedByCycle({
        'a_pages': {'b_pages'},
        'b_pages': {'a_pages'},
      }),
      {'a_pages', 'b_pages'},
    );
    expect(
      _blockedByCycle({
        'a_pages': {'b_pages'},
        'b_pages': {'c_pages'},
      }),
      isEmpty,
    );
  });

  test('detects cycles through dev dependencies on pages or bull_ui', () {
    const sections = {'dependencies', 'dev_dependencies'};
    expect(
      _blockedByCycle({
        'bull_ui': _visualEdges({
          'dev_dependencies': {'a_pages': null},
        }, sections),
        'a_pages': _visualEdges({
          'dependencies': {'bull_ui': null},
        }, sections),
      }),
      {'bull_ui', 'a_pages'},
    );
    expect(
      _blockedByCycle({
        'a_pages': _visualEdges({
          'dev_dependencies': {'b_pages': null},
        }, sections),
        'b_pages': _visualEdges({
          'dev_dependencies': {'a_pages': null},
        }, sections),
      }),
      {'a_pages', 'b_pages'},
    );
  });

  test('discovers a nonempty pages directory without a manifest', () {
    const features = 'test/architecture/fixtures/novlang/features';
    const path = 'features/foo/pages';
    final directories = _pageDirectories(Directory(features), {});
    expect(directories, {path});
    final pubspec = _pagesPubspec(Directory('$features/foo/pages'));
    expect(pubspec, isNull);
    expect(_memberErrors(path, pubspec, {}, {}, {}), [
      contains('not in workspace:'),
      endsWith('missing a valid pubspec.yaml'),
    ]);
  });

  test('rejects a member outside the workspace and an extra barrel', () {
    expect(
      _memberErrors(
        'features/bull_exchange/pages',
        loadYaml('name: exchange_pages\nresolution: workspace') as YamlMap,
        {},
        {'exchange_pages.dart', 'second.dart'},
        {},
      ),
      [contains('not in workspace:'), endsWith('second.dart')],
    );
  });

  test('rejects plugins, dependency overrides and runtime dependencies', () {
    const path = 'features/receive/pages';
    final pubspec = loadYaml('''
name: receive_pages
resolution: workspace
dependencies:
  get_it:
dev_dependencies:
  flutter_test:
    sdk: flutter
  receive:
  url_launcher:
  secrets:
  atlas:
  bull_ui_catalogue:
flutter:
  plugin: {}
dependency_overrides: {}
''') as YamlMap;
    expect(
      _memberErrors(path, pubspec, {path}, {'receive_pages.dart'}, {}),
      unorderedEquals([
        endsWith('dependency_overrides'),
        endsWith('Flutter plugin'),
        endsWith('dependency on get_it'),
        for (final dependency in [
          'receive',
          'url_launcher',
          'secrets',
          'atlas',
          'bull_ui_catalogue',
        ])
          endsWith('dev_dependency on $dependency'),
      ]),
    );
  });
}

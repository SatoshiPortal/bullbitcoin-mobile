import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'workspace_sources.dart';

/// Reviewed direct dependencies between visual members, not runtime features.
const kAllowedCrossPagesEdges = <String, Set<String>>{};

const _foundations = {
  'flutter',
  'flutter_localizations',
  'intl',
  'material_ui',
  'cupertino_ui',
  'bull_ui',
  'primitives',
};
const _excludedSdkLibraries = {'ffi', 'io', 'mirrors', 'isolate'};
const _viewerPaths = {'packages/atlas', 'packages/bull_ui_catalogue'};

Iterable<String> _declared(Map<Object?, Object?> pubspec, String section) =>
    (pubspec[section] as Map?)?.keys.cast<String>() ?? const [];

String _pagesName(String directory) {
  final owner = featurePagesPath.firstMatch(directory)?.group(1) ?? '';
  return '${owner.replaceFirst(RegExp(r'^bull_'), '')}_pages';
}

Iterable<String> _memberErrors(
  String directory,
  Map<Object?, Object?> pubspec,
  Set<String> workspace,
  Set<String> libraries,
  Map<String, Set<String>> edges,
) sync* {
  final name = _pagesName(directory);
  if (!workspace.contains(directory)) yield '$directory is not in workspace:';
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
}

bool _allowedUri(
  String name,
  String file,
  String text,
  Set<String> dependencies,
  Map<String, Set<String>> edges,
) {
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
    if (package == 'bull_ui') return text == 'package:bull_ui/bull_ui.dart';
    if (_foundations.contains(package)) return true;
    return (edges[name]?.contains(package) ?? false) &&
        text == 'package:$package/$package.dart';
  }
  if (uri.hasScheme || uri.path.startsWith('/') || uri.path.isEmpty) {
    return false;
  }
  var depth = p.posix.split(file).length - 1;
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
  String name,
  String file,
  String source,
  Set<String> dependencies,
  Map<String, Set<String>> edges,
) sync* {
  final unit = parseString(content: source, path: file).unit;
  for (final directive in unit.directives) {
    for (final uri in directiveUris(directive)) {
      if (!_allowedUri(name, file, uri, dependencies, edges)) {
        yield '$name/lib/$file has an unapproved directive URI: $uri';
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
  test(
    'visual members only use approved direct dependencies and public APIs',
    () {
      final workspace = (readPubspec('.')['workspace'] as List)
          .cast<String>()
          .toSet();
      final directories = {
        ...workspace.where(featurePagesPath.hasMatch),
        for (final owner in Directory(
          'features',
        ).listSync().whereType<Directory>())
          if (File('${owner.path}/pages/pubspec.yaml').existsSync())
            '${owner.path}/pages',
      };
      final known = directories.map(_pagesName).toSet();
      final errors = <String>[];
      final graph = <String, Set<String>>{};
      for (final directory in directories) {
        final pubspec = readPubspec(directory);
        final lib = Directory('$directory/lib');
        final libraries = <String, File>{
          if (lib.existsSync())
            for (final file in lib.listSync(
              recursive: true,
              followLinks: false,
            ))
              if (file is File && file.path.endsWith('.dart'))
                p.posix.relative(file.path, from: lib.path): file,
        };
        final name = _pagesName(directory);
        final dependencies = _declared(pubspec, 'dependencies').toSet();
        graph[name] = dependencies.intersection(known);
        errors.addAll(
          _memberErrors(
            directory,
            pubspec,
            workspace,
            libraries.keys.toSet(),
            kAllowedCrossPagesEdges,
          ),
        );
        for (final entry in libraries.entries) {
          errors.addAll(
            _directiveErrors(
              name,
              entry.key,
              entry.value.readAsStringSync(),
              dependencies,
              kAllowedCrossPagesEdges,
            ),
          );
        }
        if (File('$directory/l10n.yaml').existsSync() &&
            File('${p.dirname(directory)}/l10n.yaml').existsSync()) {
          errors.add('$directory and its runtime both declare l10n.yaml');
        }
      }
      expect(errors, isEmpty, reason: errors.join('\n'));
      expect(
        _blockedByCycle(graph),
        isEmpty,
        reason: 'Declared pages dependency cycle',
      );
      expect(
        _blockedByCycle(kAllowedCrossPagesEdges),
        isEmpty,
        reason: 'Reviewed pages dependency cycle',
      );
      for (final entry in kAllowedCrossPagesEdges.entries) {
        expect(
          graph[entry.key],
          entry.value,
          reason: 'Keep reviewed edges in sync with ${entry.key}',
        );
      }
    },
  );

  test(
    'production packages never declare pages dependencies, even for tests',
    () {
      final members = workspaceMembers();
      final errors = <String>[];
      for (final path in members.values.where(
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
import 'package:coins_pages/coins_pages.dart';
part '../../lib/src/escape.dart';
''';
      expect(
        _directiveErrors('receive_pages', 'src/page.dart', source, {
          'bull_ui',
          'coins_pages',
        }, {}),
        unorderedEquals([
          for (final uri in [
            'package:receive/receive.dart',
            'dart:io',
            'package:bull_ui/src/widget.dart',
            'package:coins_pages/coins_pages.dart',
            '../../lib/src/escape.dart',
          ])
            endsWith(uri),
        ]),
      );
      expect(
        _directiveErrors(
          'receive_pages',
          'src/page.dart',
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
          'receive_pages',
          'src/page.dart',
          "part of '../../runtime.dart';",
          {},
          {},
        ),
        [endsWith('../../runtime.dart')],
      );
    },
  );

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
      ]),
    );
  });
}

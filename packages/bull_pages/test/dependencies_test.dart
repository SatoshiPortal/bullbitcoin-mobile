import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

/// The packages a page may depend on.
///
/// Every one of them compiles for the browser, which is the whole point of this
/// package: `packages/atlas` renders these pages on the web build, and the
/// atlas itself may only import this package, `bull_ui`, `primitives`,
/// `material_ui` and `go_router`. Adding a dependency here is adding one to the
/// web build, so it is a deliberate decision, not a convenience.
const Set<String> _allowedPackages = {
  'flutter',
  'flutter_localizations',
  'material_ui',
  'cupertino_ui',
  'bull_ui',
  'primitives',
};

/// `dart:` libraries that exist only on a platform the browser does not have.
///
/// A page that imports one of them cannot compile for the atlas web build, and
/// on the app side it would smuggle I/O into a presentational widget.
const Set<String> _platformOnlyLibraries = {
  'dart:io',
  'dart:ffi',
  'dart:html',
  'dart:mirrors',
};

/// `import`/`export` directives with their URI, one match per directive.
final _directive = RegExp(
  r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''',
  multiLine: true,
);

void main() {
  // `flutter test` runs with the package root as the working directory.
  final packageRoot = Directory.current.path;
  final pubspecFile = File(p.join(packageRoot, 'pubspec.yaml'));

  test('the workspace member and its runtime dependencies are in the allowlist', () {
    expect(
      pubspecFile.existsSync(),
      isTrue,
      reason: 'Run this test from packages/bull_pages.',
    );
    final pubspec = loadYaml(pubspecFile.readAsStringSync()) as YamlMap;

    expect(pubspec['name'], 'bull_pages');
    expect(
      pubspec['resolution'],
      'workspace',
      reason:
          'bull_pages resolves through the root pubspec.lock like every other '
          'member; a standalone resolution would fork the dependency graph.',
    );

    final dependencies = _keys(pubspec['dependencies']);
    expect(
      dependencies.difference(_allowedPackages),
      isEmpty,
      reason:
          'A page may only depend on ${_allowedPackages.join(', ')}. A native '
          'dependency (drift, sqlite3, secure storage, the Rust bridge) breaks '
          'the atlas web build and usually means business logic leaked into '
          'the page: keep it in the owning feature.',
    );

    final devDependencies = _keys(pubspec['dev_dependencies']);
    expect(
      devDependencies,
      contains('flutter_test'),
      reason: 'Every page ships a widget test.',
    );
  });

  test('no page imports a platform-only library or an unlisted package', () {
    final lib = Directory(p.join(packageRoot, 'lib'));
    expect(lib.existsSync(), isTrue, reason: 'packages/bull_pages/lib');

    final offenders = <String>[];
    for (final file in lib.listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      final relative = p.relative(file.path, from: packageRoot);
      for (final match in _directive.allMatches(file.readAsStringSync())) {
        final uri = match.group(1) ?? '';
        if (uri.startsWith('dart:')) {
          if (_platformOnlyLibraries.contains(uri)) {
            offenders.add('$relative imports $uri');
          }
          continue;
        }
        if (!uri.startsWith('package:')) continue;
        final name = uri.substring('package:'.length).split('/').first;
        if (name == 'bull_pages') continue;
        if (!_allowedPackages.contains(name)) {
          offenders.add('$relative imports package:$name/...');
        }
      }
    }

    expect(
      offenders,
      isEmpty,
      reason:
          'A page stays presentational and web-compilable: it imports the '
          'design system and the SDK, never a feature package or a '
          'platform-only library. Move the behaviour to the owning feature and '
          'pass its result in:\n${offenders.join('\n')}',
    );
  });
}

Set<String> _keys(Object? section) => section is YamlMap
    ? section.keys.map((key) => key.toString()).toSet()
    : <String>{};

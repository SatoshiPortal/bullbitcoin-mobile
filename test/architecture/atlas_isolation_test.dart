import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

/// The app atlas is a dev-only workspace member (`packages/atlas`).
///
/// It is listed in the root `workspace:` block so the shared lockfile resolves
/// it, like `packages/bull_ui_catalogue`, and the app never depends on it: no
/// release build compiles the viewer or its fixtures. This test is the guard
/// that keeps it that way in both directions.
void main() {
  final pubspec = loadYaml(File('pubspec.yaml').readAsStringSync()) as YamlMap;

  test('the app never depends on the atlas package', () {
    for (final section in const [
      'dependencies',
      'dev_dependencies',
      'dependency_overrides',
    ]) {
      final declarations = pubspec[section];
      expect(
        declarations is YamlMap && declarations.containsKey('atlas'),
        isFalse,
        reason:
            'packages/atlas is dev-only: remove `atlas:` from the root '
            'pubspec.yaml $section, and keep it a workspace member only.',
      );
    }
  });

  test('the atlas stays a declared workspace member', () {
    final workspace = pubspec['workspace'];
    expect(workspace, isA<YamlList>());
    expect(
      (workspace! as YamlList).cast<String>(),
      contains('packages/atlas'),
      reason:
          'packages/atlas must stay in the root workspace: block so the '
          'shared lockfile resolves it.',
    );
  });

  test('no app source imports package:atlas/', () {
    final violations = <String>[
      for (final path in _dartFiles(['lib', 'features', 'integration_test']))
        if (_imports(path, 'package:atlas/')) '$path imports package:atlas/',
    ];

    expect(
      violations,
      isEmpty,
      reason:
          'the atlas is a dev-only package the app never compiles; remove '
          'these imports:\n${violations.join('\n')}',
    );
  });

  test('the atlas package never imports the app package', () {
    final violations = <String>[
      for (final path in _dartFiles([
        'packages/atlas/lib',
        'packages/atlas/tool',
        'packages/atlas/test',
      ]))
        if (_imports(path, 'package:bb_mobile/'))
          '$path imports package:bb_mobile/',
    ];

    expect(
      violations,
      isEmpty,
      reason:
          'packages/atlas may use feature and package members, never the app '
          'package:\n${violations.join('\n')}',
    );
  });
}

/// Every non-generated Dart file under [roots], skipping build output.
Iterable<String> _dartFiles(List<String> roots) sync* {
  for (final root in roots) {
    final directory = Directory(root);
    if (!directory.existsSync()) continue;
    for (final entity in directory.listSync(recursive: true)) {
      if (entity is! File) continue;
      final path = p.normalize(entity.path);
      if (p.extension(path) != '.dart') continue;
      final segments = p.split(path);
      if (segments.contains('build') || segments.contains('.dart_tool')) {
        continue;
      }
      yield path;
    }
  }
}

bool _imports(String path, String prefix) {
  final unit = parseString(
    content: File(path).readAsStringSync(),
    path: path,
    throwIfDiagnostics: false,
  ).unit;
  for (final directive in unit.directives) {
    final uri = switch (directive) {
      ImportDirective(:final uri) || ExportDirective(:final uri) => uri,
      _ => null,
    };
    if (uri?.stringValue?.startsWith(prefix) ?? false) return true;
  }
  return false;
}

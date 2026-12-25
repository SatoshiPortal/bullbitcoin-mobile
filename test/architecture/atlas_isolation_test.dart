import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'workspace_sources.dart';

const _viewers = {'atlas', 'bull_ui_catalogue'};

/// The app atlas is a dev-only workspace member (`packages/atlas`).
///
/// It is listed in the root `workspace:` block so the shared lockfile resolves
/// it, like `packages/bull_ui_catalogue`, and the app never depends on it: no
/// release build compiles the viewer or its fixtures. This test is the guard
/// that keeps it that way in both directions.
void main() {
  final pubspec = loadYaml(File('pubspec.yaml').readAsStringSync()) as YamlMap;

  test(
    'only the workspace, never production members, declares the viewers',
    () {
      for (final path in ['.', ...workspaceMembers().values]) {
        if (_viewers.any((name) => path == 'packages/$name')) continue;
        for (final section in [
          'dependencies',
          'dev_dependencies',
          'dependency_overrides',
        ]) {
          final declarations = readPubspec(path)[section];
          if (declarations is! YamlMap) continue;
          expect(
            declarations.keys.toSet().intersection(_viewers),
            isEmpty,
            reason: '$path/pubspec.yaml $section',
          );
        }
      }
    },
  );

  test('the atlas stays a declared workspace member', () {
    final workspace = pubspec['workspace'];
    expect(workspace, isA<YamlList>());
    expect(
      (workspace! as YamlList).cast<String>(),
      containsAll(_viewers.map((name) => 'packages/$name')),
      reason:
          'packages/atlas must stay in the root workspace: block so the '
          'shared lockfile resolves it.',
    );
  });

  test('no app or foundation source reaches the dev-only viewers', () {
    final members = workspaceMembers();
    final violations = <String>[
      for (final path in _dartFiles([
        'lib',
        'features',
        'packages',
        'integration_test',
        'test',
      ]))
        if (!_viewers.contains(sourceOwner(path, members)))
          ..._deniedImports(path, _viewers, members),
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
    final members = workspaceMembers();
    final forbidden = {
      'bb_mobile',
      for (final entry in members.entries)
        if (entry.value.startsWith('features/') &&
            !featurePagesPath.hasMatch(entry.value))
          entry.key,
    };
    final violations = <String>[
      for (final path in _dartFiles([
        'packages/atlas/lib',
        'packages/atlas/tool',
        'packages/atlas/test',
      ]))
        ..._deniedImports(path, forbidden, members),
    ];

    expect(
      violations,
      isEmpty,
      reason:
          'The atlas may use visual members, never runtime features or the app shell:\n'
          '${violations.join('\n')}',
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

Iterable<String> _deniedImports(
  String path,
  Set<String> forbidden,
  Map<String, String> members,
) sync* {
  final unit = parseString(
    content: File(path).readAsStringSync(),
    path: path,
    throwIfDiagnostics: false,
  ).unit;
  for (final text in unit.directives.expand(directiveUris)) {
    final uri = Uri.parse(text);
    final String? target;
    if (uri.scheme == 'package') {
      target = uri.pathSegments.firstOrNull;
    } else if (!uri.hasScheme || uri.scheme == 'file') {
      final relative = p.relative(
        File(path).absolute.uri.resolveUri(uri).toFilePath(),
      );
      target = relative.startsWith('lib/')
          ? 'bb_mobile'
          : sourceOwner(relative, members);
    } else {
      continue;
    }
    if (forbidden.contains(target)) yield '$path -> $text';
  }
}

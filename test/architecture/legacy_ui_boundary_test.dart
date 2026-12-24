import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'workspace_sources.dart';

const _retiredDirectories = ['lib/core/widgets', 'lib/core/screens'];

Iterable<File> _dartSources(Directory directory) sync* {
  if (!directory.existsSync()) return;
  for (final entry in directory.listSync(followLinks: false)) {
    if (entry is File && p.extension(entry.path) == '.dart') {
      yield entry;
    }
    if (entry is Directory) {
      final name = p.basename(entry.path);
      if (name.startsWith('.') || name == 'build' || name == 'node_modules') {
        continue;
      }
      yield* _dartSources(entry);
    }
  }
}

Iterable<File> _inScopeSources(String root, Iterable<String> members) sync* {
  final seen = <String>{};
  for (final path in {'lib', 'test', 'integration_test', 'tools', ...members}) {
    for (final file in _dartSources(Directory(p.join(root, path)))) {
      final normalized = p.normalize(file.path);
      if (seen.add(normalized)) yield File(normalized);
    }
  }
}

Iterable<String> _retiredReferences(File source) sync* {
  final unit = parseString(
    content: source.readAsStringSync(),
    path: source.path,
    throwIfDiagnostics: false,
  ).unit;
  for (final reference in unit.directives.expand(directiveUris)) {
    const appPackage = 'package:bb_mobile/';
    final target = p.normalize(
      reference.startsWith(appPackage)
          ? p.join('lib', reference.substring(appPackage.length))
          : p.join(p.dirname(source.path), reference),
    );
    if (_retiredDirectories.any(
      (directory) => target == directory || p.isWithin(directory, target),
    )) {
      yield '${source.path}: $reference';
    }
  }
}

void main() {
  test(
    'source scan ignores directories outside the app and declared members',
    () {
      final root = Directory.systemTemp.createTempSync('legacy-ui-boundary-');
      addTearDown(() => root.deleteSync(recursive: true));
      const inScope = [
        'lib/app.dart',
        'test/app_test.dart',
        'integration_test/app_test.dart',
        'tools/app_icons/bin/main.dart',
        'features/declared/test/widget_test.dart',
        'features/declared/pages/lib/page.dart',
        'packages/declared/example/lib/main.dart',
      ];
      for (final path in [
        ...inScope,
        'scratch/copy.dart',
        'packages/undeclared/lib/copy.dart',
        'features/declared/build/copy.dart',
      ]) {
        File(p.join(root.path, path))
          ..createSync(recursive: true)
          ..writeAsStringSync(
            "import 'package:bb_mobile/core/widgets/old.dart';",
          );
      }
      final sources = _inScopeSources(root.path, [
        'features/declared',
        'features/declared/pages',
        'features/declared/./pages',
        'packages/declared',
      ]);
      expect(
        sources.map((file) => p.relative(file.path, from: root.path)),
        unorderedEquals(inScope),
      );
      expect(sources.expand(_retiredReferences), hasLength(inScope.length));
    },
  );

  test('the retired core UI directories stay absent', () {
    final present = _retiredDirectories.where(
      (directory) =>
          FileSystemEntity.typeSync(directory, followLinks: false) !=
          FileSystemEntityType.notFound,
    );
    expect(present, isEmpty);
  });

  test('Dart sources never reference retired core UI', () {
    final references = _inScopeSources(
      '.',
      workspaceMembers().values,
    ).expand(_retiredReferences).toList()..sort();
    expect(references, isEmpty);
  });
}

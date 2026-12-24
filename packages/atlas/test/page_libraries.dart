import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import '../tool/atlas_paths.dart';

final _featurePaths = RegExp(r'^features/[^/]+(?:/pages)?$');

Map<String, String> featureMembers() {
  final manifest = loadYaml(
    File(p.join(atlasRepositoryRoot, 'pubspec.yaml')).readAsStringSync(),
  ) as YamlMap;
  return {
    for (final directory in (manifest['workspace'] as List).cast<String>())
      if (_featurePaths.hasMatch(directory))
        (loadYaml(
              File(p.join(atlasRepositoryRoot, directory, 'pubspec.yaml'))
                  .readAsStringSync(),
            ) as YamlMap)['name']
            as String: p.join(
          atlasRepositoryRoot,
          directory,
          'lib',
        ),
  };
}

Map<String, String> pageMembers() =>
    featureMembers()
      ..removeWhere((_, path) => !path.endsWith(p.join('pages', 'lib')));

/// The public classes actually reachable from the legacy and owner barrels.
Set<String> exportedPageClasses() {
  final libraries = {
    'bull_ui': p.join(atlasRepositoryRoot, 'packages', 'bull_ui', 'lib'),
    ...pageMembers(),
  };
  Set<String> exportedBy(String file, Set<String> active) {
    if (!active.add(file)) return {};
    final unit = parseString(
      content: File(file).readAsStringSync(),
      path: file,
    ).unit;
    final classes = {
      for (final declaration in unit.declarations.whereType<ClassDeclaration>())
        if (!declaration.namePart.typeName.lexeme.startsWith('_'))
          declaration.namePart.typeName.lexeme,
    };
    for (final directive in unit.directives.whereType<ExportDirective>()) {
      final children = <String>{};
      for (final text in [
        directive.uri.stringValue,
        ...directive.configurations.map((config) => config.uri.stringValue),
      ].whereType<String>()) {
        final uri = Uri.parse(text);
        final String? target;
        if (uri.scheme == 'package') {
          final root = libraries[uri.pathSegments.first];
          target = root == null
              ? null
              : p.joinAll([root, ...uri.pathSegments.skip(1)]);
        } else {
          target = uri.hasScheme
              ? null
              : File(file).uri.resolveUri(uri).toFilePath();
        }
        if (target != null) {
          children.addAll(exportedBy(p.normalize(target), active));
        }
      }
      for (final combinator in directive.combinators) {
        switch (combinator) {
          case ShowCombinator(:final shownNames):
            children.retainAll(shownNames.map((name) => name.name));
          case HideCombinator(:final hiddenNames):
            children.removeAll(hiddenNames.map((name) => name.name));
        }
      }
      classes.addAll(children);
    }
    active.remove(file);
    return classes;
  }

  return {
    for (final entry in libraries.entries)
      if (entry.key != 'bull_ui' ||
          File(p.join(entry.value, 'pages.dart')).existsSync())
        ...exportedBy(
          p.join(
            entry.value,
            entry.key == 'bull_ui' ? 'pages.dart' : '${entry.key}.dart',
          ),
          {},
        ),
  };
}

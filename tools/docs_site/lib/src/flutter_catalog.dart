import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:yaml/yaml.dart';

import 'git_snapshot.dart';

const atlasManifestPath = 'packages/atlas/manifest.yaml';
const widgetbookRegistryPath =
    'packages/bull_ui_catalogue/lib/catalogue_components.dart';
const _legacyWidgetbookMainPath = 'packages/bull_ui_catalogue/lib/main.dart';
const _legacyWidgetbookRegistryPath =
    'packages/bull_ui_catalogue/lib/main.directories.g.dart';

typedef AtlasEntry = ({
  String id,
  String flow,
  String title,
  String status,
  String? walletPath,
});
typedef WidgetbookCase = ({String path, List<String> names});

final class FlutterCatalog {
  final List<AtlasEntry> atlas;
  final List<WidgetbookCase> cases;

  FlutterCatalog._(this.atlas, this.cases);

  static Future<FlutterCatalog> read(GitBlobs blobs) async {
    final current = blobs.hasFile(widgetbookRegistryPath);
    return FlutterCatalog.parse(
      atlasManifest: await blobs.readText(atlasManifestPath),
      widgetbookRegistry: await blobs.readText(
        current ? widgetbookRegistryPath : _legacyWidgetbookRegistryPath,
      ),
      // --sha can select a published revision from before Widgetbook 4.
      legacyWidgetbookMain: current
          ? null
          : await blobs.readText(_legacyWidgetbookMainPath),
    );
  }

  factory FlutterCatalog.parse({
    required String atlasManifest,
    required String widgetbookRegistry,
    String? legacyWidgetbookMain,
  }) => FlutterCatalog._(
    List.unmodifiable(_atlasEntries(atlasManifest)),
    List.unmodifiable(
      legacyWidgetbookMain == null
          ? _widgetbookCases(widgetbookRegistry)
          : _legacyWidgetbookCases(legacyWidgetbookMain, widgetbookRegistry),
    ),
  );

  Set<String> get atlasIds => atlas.map((entry) => entry.id).toSet();
  Set<String> get widgetbookPaths => cases.map((item) => item.path).toSet();
}

Iterable<AtlasEntry> _atlasEntries(String text) sync* {
  final document = loadYaml(text);
  if (document is! YamlMap ||
      document['version'] != 1 ||
      document['entries'] is! YamlList) {
    throw const FormatException(
      'Unsupported Atlas manifest at $atlasManifestPath',
    );
  }
  final seen = <String>{};
  for (final entry in document['entries'] as YamlList) {
    if (entry is! YamlMap) {
      throw const FormatException('Invalid Atlas manifest entry');
    }
    String field(String key) {
      final value = entry[key];
      if (value is! String || value.trim().isEmpty) {
        throw FormatException('Atlas entry ${entry['id']} is missing "$key"');
      }
      return value;
    }

    final id = field('id');
    if (!RegExp(r'^[a-z0-9][a-z0-9_-]*$').hasMatch(id) || !seen.add(id)) {
      throw FormatException('Invalid or duplicate Atlas entry ID "$id"');
    }
    yield (
      id: id,
      flow: field('flow'),
      title: field('title'),
      status: field('status'),
      walletPath: entry['path'] == null ? null : field('path'),
    );
  }
  if (seen.isEmpty) {
    throw const FormatException('No entries in the Atlas manifest');
  }
}

CompilationUnit _parseDart(String text, String source) {
  final result = parseString(
    content: text,
    path: source,
    throwIfDiagnostics: false,
  );
  if (result.errors.firstOrNull case final error?) {
    final location = result.lineInfo.getLocation(error.offset);
    throw FormatException('$source:${location.lineNumber}: ${error.message}');
  }
  return result.unit;
}

Expression? _argument(ArgumentList arguments, String name) => arguments
    .arguments
    .whereType<NamedArgument>()
    .where((item) => item.name.lexeme == name)
    .firstOrNull
    ?.argumentExpression;

(String, ArgumentList) _call(CollectionElement node) => switch (node) {
  MethodInvocation(:final methodName, :final argumentList, :final target) => (
    target == null
        ? methodName.name
        : '${target.toSource()}.${methodName.name}',
    argumentList,
  ),
  InstanceCreationExpression(:final constructorName, :final argumentList) => (
    constructorName.toSource(),
    argumentList,
  ),
  _ => throw FormatException('Expected a literal Widgetbook item: $node'),
};

String? _stringArgument(ArgumentList arguments, String name) {
  final value = _argument(arguments, name);
  return value is StringLiteral ? value.stringValue : null;
}

bool _validLabel(String label) =>
    label.trim().isNotEmpty &&
    !label.contains('/') &&
    label != '.' &&
    label != '..';

WidgetbookCase _case(List<String> names, Set<String> seen) {
  final path = names.join('/').replaceAll(' ', '-').toLowerCase();
  if (!seen.add(path)) {
    throw FormatException('Duplicate Widgetbook case path "$path"');
  }
  return (path: path, names: List.unmodifiable(names));
}

Iterable<WidgetbookCase> _widgetbookCases(String registry) sync* {
  final unit = _parseDart(registry, widgetbookRegistryPath);
  final declaration = unit.declarations
      .whereType<FunctionDeclaration>()
      .where((node) => node.name.lexeme == 'catalogueComponents')
      .singleOrNull;
  final body = declaration?.functionExpression.body;
  if (body is! ExpressionFunctionBody || body.expression is! ListLiteral) {
    throw const FormatException('Expected a literal Widgetbook component list');
  }
  final components = body.expression as ListLiteral;
  final seen = <String>{};
  for (final element in components.elements) {
    final (kind, arguments) = _call(element);
    final name = _stringArgument(arguments, 'name');
    final path = _stringArgument(arguments, 'path');
    final folders = [
      if (path != null)
        for (final folder in path.split('/'))
          if (folder.startsWith('[') && folder.endsWith(']'))
            folder.substring(1, folder.length - 1)
          else
            folder,
    ];
    final stories = _argument(arguments, 'stories');
    if (kind != 'Component' ||
        name == null ||
        !_validLabel(name) ||
        (_argument(arguments, 'path') != null && path == null) ||
        folders.any((folder) => !_validLabel(folder)) ||
        stories is! ListLiteral ||
        stories.elements.isEmpty) {
      throw FormatException(
        'Expected a literal Widgetbook component: $element',
      );
    }
    for (final story in stories.elements) {
      final (kind, arguments) = _call(story);
      final label = _stringArgument(arguments, 'name');
      if ((kind != 'CatalogueStory' && kind != 'CatalogueStory.withArgs') ||
          label == null ||
          !_validLabel(label)) {
        throw FormatException('Expected a literal Widgetbook story: $story');
      }
      yield _case([...folders, name, label], seen);
    }
  }
  if (seen.isEmpty) {
    throw const FormatException('No stories in the Widgetbook component list');
  }
}

Iterable<WidgetbookCase> _legacyWidgetbookCases(
  String main,
  String registry,
) sync* {
  final unit = _parseDart(main, _legacyWidgetbookMainPath);
  final owner = unit.declarations.whereType<ClassDeclaration>().singleWhere(
    (node) => node.namePart.typeName.lexeme == 'BullUiCatalogue',
    orElse: () => throw const FormatException(
      'Missing BullUiCatalogue in $_legacyWidgetbookMainPath',
    ),
  );
  final build = owner.body.members.whereType<MethodDeclaration>().singleWhere(
    (node) => node.name.lexeme == 'build',
  );
  final root = switch (build.body) {
    ExpressionFunctionBody(:final expression) => expression,
    BlockFunctionBody(:final block) when block.statements.length == 1 =>
      switch (block.statements.single) {
        ReturnStatement(:final expression) => expression,
        _ => null,
      },
    _ => null,
  };
  // Static, parse-only contract: fail closed on computed directories rather
  // than silently publish a partial inventory or execute workspace Dart.
  if (root is! MethodInvocation ||
      root.target?.toSource() != 'Widgetbook' ||
      root.methodName.name != 'material') {
    throw const FormatException(
      'Expected Widgetbook.material in BullUiCatalogue.build',
    );
  }
  final locations = _argument(root.argumentList, 'directories');
  final registryUnit = _parseDart(registry, _legacyWidgetbookRegistryPath);
  final registered = registryUnit.declarations
      .whereType<TopLevelVariableDeclaration>()
      .expand((item) => item.variables.variables)
      .where((variable) => variable.name.lexeme == 'directories')
      .firstOrNull
      ?.initializer;
  if (locations is! ListLiteral || registered is! ListLiteral) {
    throw const FormatException('Expected literal Widgetbook directory lists');
  }
  final seen = <String>{};
  var expanded = false;
  Iterable<WidgetbookCase> walk(
    ListLiteral list,
    List<String> parents, {
    bool allowRegistry = false,
  }) sync* {
    for (final element in list.elements) {
      if (allowRegistry &&
          element is SpreadElement &&
          element.expression is SimpleIdentifier &&
          element.expression.toSource() == 'directories' &&
          !expanded) {
        expanded = true;
        yield* walk(registered, parents);
        continue;
      }
      final (kind, arguments) = switch (element) {
        MethodInvocation(:final methodName, :final argumentList) => (
          methodName.name,
          argumentList,
        ),
        InstanceCreationExpression(
          :final constructorName,
          :final argumentList,
        ) =>
          (constructorName.type.name.lexeme, argumentList),
        _ => throw FormatException(
          'Unsupported Widgetbook directory item: ${element.toSource()}',
        ),
      };
      final name = _argument(arguments, 'name');
      final label = name is StringLiteral ? name.stringValue : null;
      if (label == null || !_validLabel(label)) {
        throw FormatException(
          'Expected a literal Widgetbook name: ${element.toSource()}',
        );
      }
      final names = [...parents, label];
      if (kind == 'WidgetbookUseCase') {
        yield _case(names, seen);
      } else {
        final property = switch (kind) {
          'WidgetbookFolder' || 'WidgetbookCategory' => 'children',
          'WidgetbookComponent' => 'useCases',
          _ => throw FormatException('Unsupported Widgetbook node "$kind"'),
        };
        final children = _argument(arguments, property);
        if (children is! ListLiteral) {
          throw FormatException(
            'Expected a literal Widgetbook $property list for "$label"',
          );
        }
        yield* walk(children, names);
      }
    }
  }

  yield* walk(locations, const [], allowRegistry: true);
  if (!expanded || seen.isEmpty) {
    throw const FormatException(
      'Missing mounted Widgetbook registry or use cases',
    );
  }
}

import 'dart:convert';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'drift_schema.dart';
import 'git_snapshot.dart';

const databaseManifest = 'tools/docs_site/databases.json';
const _pricerSource = 'packages/bull_pricer/lib/src/data/pricer_database.dart';
final _exportPattern = RegExp(r'(?:^|/)schemas/[^/]+/[^/]+_v([0-9]+)\.json$');
final _nonProduction = RegExp(
  r'(?:^|/)(?:test|integration_test|test_driver|example|fixtures|generated)/',
);
final _generatedDart = RegExp(
  r'\.(?:g|drift|freezed|steps|mocks|gr|config)\.dart$',
);
final _workspaceMember = RegExp(r'^(?:packages|features)/[^/]+/');

enum CutoverRole { source, owner, none }

enum ReferenceStatus { established, inferred }

typedef Database = ({
  String id,
  String className,
  String source,
  String package,
  String group,
  String devicePath,
  String? standalonePath,
  bool encrypted,
  CutoverRole cutover,
  DriftSchema? schema,
});

typedef ReferenceEndpoint = ({String database, String table, String column});
typedef DatabaseReference = ({
  ReferenceEndpoint from,
  ReferenceEndpoint to,
  ReferenceStatus status,
  String evidence,
  String? supportingEvidence,
  String note,
});

final class DatabaseCatalog {
  final List<Database> databases;
  final List<DatabaseReference> references;
  final String? cutoverEvidence;

  DatabaseCatalog._(this.databases, this.references, this.cutoverEvidence);

  static Future<DatabaseCatalog> read(
    GitSnapshot snapshot,
    GitBlobs blobs,
  ) async {
    try {
      return await _readCatalog(snapshot, blobs);
    } on TypeError catch (error) {
      throw FormatException('$databaseManifest: malformed manifest ($error)');
    }
  }
}

Future<DatabaseCatalog> _readCatalog(
  GitSnapshot snapshot,
  GitBlobs blobs,
) async {
  final manifest =
      jsonDecode(await blobs.readText(databaseManifest)) as JsonObject;
  final discovered = <(String, String)>{};
  for (final source in snapshot.dartFilesMentioning('DriftDatabase')) {
    if (!RegExp(r'(^|/)lib/').hasMatch(source) ||
        _nonProduction.hasMatch(source.replaceFirst(_workspaceMember, '')) ||
        _generatedDart.hasMatch(source)) {
      continue;
    }
    for (final name in _annotatedClasses(
      source,
      await blobs.readText(source),
    )) {
      discovered.add((source, name));
    }
  }
  final exports = <String, Map<int, String>>{};
  for (final path in snapshot.blobs.keys) {
    final match = _exportPattern.firstMatch(path);
    final version = int.tryParse(match?.group(1) ?? '');
    if (version == null) continue;
    final versions = exports.putIfAbsent(p.posix.dirname(path), () => {});
    if (version < 1 || versions.containsKey(version)) {
      throw FormatException(
        'Invalid or duplicate Drift export v$version: $path',
      );
    }
    versions[version] = path;
  }

  final declared = <(String, String)>{};
  final databases = <String, Database>{};
  final packages = <String, String>{};
  // Check inventory coverage before reading individual exports: a new
  // production database is an error even when it has no schema directory.
  final entries = (manifest['databases'] as List).cast<JsonObject>();
  for (final entry in entries) {
    final source = _required(entry, 'source');
    final name = _required(entry, 'class');
    if (!declared.add((source, name))) {
      throw FormatException('Duplicate database $name in $source');
    }
    if (!discovered.contains((source, name))) {
      throw FormatException(
        '$source: declared class $name is not annotated with @DriftDatabase',
      );
    }
  }
  for (final (path, name) in discovered.difference(declared)) {
    throw FormatException(
      '$path: $name is not declared in $databaseManifest (production Drift database)',
    );
  }

  for (final entry in entries) {
    final id = _required(entry, 'id');
    final source = _required(entry, 'source');
    final name = _required(entry, 'class');
    if (!RegExp(r'^[a-z][a-z0-9]*(?:-[a-z0-9]+)*$').hasMatch(id) ||
        id == 'index' ||
        databases.containsKey(id)) {
      throw FormatException('Invalid, reserved or duplicate database ID "$id"');
    }
    final cutover = CutoverRole.values.byName(_required(entry, 'cutover'));
    final directory = entry['exports'] as String?;
    final exception = entry['noExport'] as String?;
    DriftSchema? schema;
    if (directory == null) {
      if (id != 'pricer' ||
          name != 'PricerDatabase' ||
          source != _pricerSource ||
          cutover != CutoverRole.none ||
          exception != 'disposable-cache') {
        throw FormatException(
          '$source: $name has no declared export directory',
        );
      }
    } else {
      if (exception != null) {
        throw FormatException(
          '$source: $name declares both exports and an exception',
        );
      }
      final versions = exports.remove(directory);
      if (versions == null) {
        throw FormatException(
          '$source: no committed exports for $name in $directory',
        );
      }
      final version = versions.keys.reduce((a, b) => a > b ? a : b);
      final path = versions[version];
      if (path == null) {
        throw StateError('Missing selected export v$version in $directory');
      }
      schema = DriftSchema.parse(path, version, await blobs.readText(path));
    }
    final owner = _ownerManifest(source, snapshot);
    final String package;
    if (packages[owner] case final cached?) {
      package = cached;
    } else {
      final pubspec = loadYaml(await blobs.readText(owner));
      if (pubspec is! YamlMap || pubspec['name'] is! String) {
        throw FormatException('$owner has no package name for $source');
      }
      package = packages[owner] = pubspec['name'] as String;
    }
    databases[id] = (
      id: id,
      className: name,
      source: source,
      package: package,
      group: _required(entry, 'group'),
      devicePath: _required(entry, 'devicePath'),
      standalonePath: entry['standalonePath'] as String?,
      encrypted: entry['encrypted'] as bool,
      cutover: cutover,
      schema: schema,
    );
  }
  if (exports.isNotEmpty) {
    throw FormatException(
      'Undeclared Drift export director${exports.length == 1 ? 'y' : 'ies'}: ${exports.keys.join(', ')}',
    );
  }

  final evidence = manifest['cutoverEvidence'] as String?;
  final sources = databases.values.where(
    (db) => db.cutover == CutoverRole.source,
  );
  if (databases.values.any((db) => db.cutover != CutoverRole.none) &&
      (sources.length != 1 || evidence == null)) {
    throw const FormatException(
      'The legacy cutover requires exactly one source and an evidence file',
    );
  }
  if (evidence != null) _requireEvidence(snapshot, evidence);
  final references = <DatabaseReference>[];
  for (final value in (manifest['references'] as List).cast<JsonObject>()) {
    final from = _endpoint(_required(value, 'from'), databases);
    final to = _endpoint(_required(value, 'to'), databases);
    if (from.database == to.database) {
      throw FormatException(
        'Not an inter-database reference: ${value['from']} → ${value['to']}',
      );
    }
    final evidence = _required(value, 'evidence');
    _requireEvidence(snapshot, evidence);
    final supportingEvidence = value['supportingEvidence'] as String?;
    if (supportingEvidence != null) {
      _requireEvidence(snapshot, supportingEvidence);
    }
    references.add((
      from: from,
      to: to,
      status: ReferenceStatus.values.byName(_required(value, 'status')),
      evidence: evidence,
      supportingEvidence: supportingEvidence,
      note: _required(value, 'note'),
    ));
  }
  return DatabaseCatalog._(
    List.unmodifiable(databases.values),
    List.unmodifiable(references),
    evidence,
  );
}

String _required(JsonObject object, String key) {
  final value = object[key];
  if (value is! String || value.trim().isEmpty) {
    throw FormatException(
      '$databaseManifest: "$key" must be a nonempty string',
    );
  }
  return value;
}

String _ownerManifest(String source, GitSnapshot snapshot) {
  for (
    var directory = p.posix.dirname(source);
    ;
    directory = p.posix.dirname(directory)
  ) {
    final pubspec = p.posix.normalize(p.posix.join(directory, 'pubspec.yaml'));
    if (snapshot.blobs.containsKey(pubspec)) return pubspec;
    if (directory == '.') {
      throw FormatException('No owner pubspec.yaml for $source');
    }
  }
}

ReferenceEndpoint _endpoint(String value, Map<String, Database> databases) {
  if (value.split('.') case [final database, final table, final column]) {
    final columns = databases[database]?.schema?.tables[table]?.columns;
    if (columns?.any((item) => item.name == column) == true) {
      return (database: database, table: table, column: column);
    }
  }
  throw FormatException('Unknown logical reference endpoint "$value"');
}

void _requireEvidence(GitSnapshot snapshot, String path) {
  if (!snapshot.blobs.containsKey(path)) {
    throw FormatException('Missing evidence file "$path"');
  }
}

// Parse only committed candidate blobs. No import resolution or analysis
// context is needed to associate metadata with a class declaration.
Iterable<String> _annotatedClasses(String path, String text) sync* {
  final result = parseString(
    content: text,
    path: path,
    throwIfDiagnostics: false,
  );
  if (result.errors.firstOrNull case final error?) {
    final position = result.lineInfo.getLocation(error.offset);
    throw FormatException(
      '$path:${position.lineNumber}:${position.columnNumber}: ${error.message}',
    );
  }
  for (final declaration
      in result.unit.declarations.whereType<ClassDeclaration>()) {
    if (declaration.metadata.any(
      (annotation) => switch (annotation.name) {
        SimpleIdentifier(name: 'DriftDatabase') => true,
        PrefixedIdentifier(
          identifier: SimpleIdentifier(name: 'DriftDatabase'),
        ) =>
          true,
        _ => false,
      },
    )) {
      yield declaration.namePart.typeName.lexeme;
    }
  }
}

import 'book_source.dart';
import 'database_catalog.dart';
import 'drift_schema.dart';

Iterable<GeneratedChapter> renderDatabaseChapters(
  DatabaseCatalog catalog,
  String commit,
) sync* {
  final byId = {
    for (final database in catalog.databases) database.id: database,
  };
  yield (
    path: '${generatedChapterPrefix}index.md',
    title: 'Overview',
    markdown: _overview(catalog, byId, commit),
  );
  for (final database in catalog.databases) {
    yield (
      path: '$generatedChapterPrefix${database.id}.md',
      title: database.className,
      markdown: _databasePage(database, catalog, byId, commit),
    );
  }
}

String _overview(
  DatabaseCatalog catalog,
  Map<String, Database> byId,
  String commit,
) {
  final groups = <String, List<Database>>{};
  for (final database in catalog.databases) {
    groups.putIfAbsent(database.group, () => []).add(database);
  }
  final out = StringBuffer('''
# Database schemas

${catalog.databases.length} Drift databases. Schema versions come from the newest committed Drift export for each database. This inventory does not include native stores outside Drift.

''');
  for (final group in groups.entries) {
    out.writeln('## ${group.key}\n');
    out.writeln('| Database | Package | Schema |');
    out.writeln('| --- | --- | --- |');
    for (final db in group.value) {
      out.writeln(
        '| ${_databaseLink(db)} | ${_code(db.package)} | ${db.schema?.version ?? 'No export (disposable cache)'} |',
      );
    }
    out.writeln();
  }
  if (catalog.databases.isNotEmpty) {
    out.writeln('''
## How databases interact

- Dotted arrows show logical references, not SQL foreign keys. See the evidence table for established and inferred relationships.
- Thick arrows show the historical one-way legacy cutover into the owner databases, not ongoing synchronization.

On a narrow screen, scroll the diagram horizontally or use the linked inventory and evidence table.

```mermaid
flowchart LR''');
    final nodes = {
      for (final (number, database) in catalog.databases.indexed)
        database.id: 'db$number',
    };
    for (final (number, group) in groups.entries.indexed) {
      out.writeln('  subgraph group$number["${_diagramLabel(group.key)}"]');
      for (final db in group.value) {
        final version = db.cutover == CutoverRole.source
            ? ' v${db.schema?.version}'
            : '';
        out.writeln(
          '    ${nodes[db.id]}["${_diagramLabel(db.className)}$version"]',
        );
      }
      out.writeln('  end');
    }
    final pairs = {
      for (final reference in catalog.references)
        (reference.from.database, reference.to.database),
    };
    for (final (from, to) in pairs) {
      out.writeln('  ${nodes[from]} -.-> ${nodes[to]}');
    }
    final legacy = catalog.databases
        .where((db) => db.cutover == CutoverRole.source)
        .firstOrNull;
    if (legacy != null) {
      for (final owner in catalog.databases.where(
        (db) => db.cutover == CutoverRole.owner,
      )) {
        out.writeln('  ${nodes[legacy.id]} ==> ${nodes[owner.id]}');
      }
    }
    out.writeln('```\n');
    if (catalog.cutoverEvidence case final evidence?) {
      out.writeln(
        '[Legacy cutover implementation](${githubSourceUrl(commit, evidence)}).\n',
      );
    }
  }
  _references(out, catalog.references, byId, commit);
  return out.toString();
}

String _databasePage(
  Database database,
  DatabaseCatalog catalog,
  Map<String, Database> byId,
  String commit,
) {
  final cutover = switch (database.cutover) {
    CutoverRole.source => 'Historical source',
    CutoverRole.owner => 'Owner destination',
    CutoverRole.none => 'Not a participant',
  };
  final out = StringBuffer('''
# ${database.className}

${_code(database.package)}

[Database schemas](index.md) · [Dart class](${githubSourceUrl(commit, database.source)})

- Group: ${database.group}
- On-device path: ${_code(database.devicePath)}
- Encryption: ${database.encrypted ? 'SQLCipher' : 'Unencrypted'}
- Legacy cutover: $cutover
''');
  if (database.standalonePath case final path?) {
    out.writeln('- Historical standalone path: ${_code(path)}');
  }
  final schema = database.schema;
  if (schema == null) {
    out.writeln('\n**No schema export.** This database is a disposable cache.');
    return out.toString();
  }
  out.writeln('''
- Schema version: ${schema.version} ([Drift JSON export](${githubSourceUrl(commit, schema.path)}))

## Entity relationship diagram

${database.cutover == CutoverRole.source ? 'The legacy diagram shows tables and participating key columns only. The tables below include every exported column.' : 'Relationships in this diagram are SQLite foreign keys within this database.'}

```mermaid''');
  final references = catalog.references.where(
    (ref) => ref.from.database == database.id || ref.to.database == database.id,
  );
  out.writeln(
    _erDiagram(
      schema,
      condensed: database.cutover == CutoverRole.source,
      logicalColumns: {
        for (final reference in references)
          for (final endpoint in [reference.from, reference.to])
            if (endpoint.database == database.id)
              (endpoint.table, endpoint.column),
      },
    ),
  );
  out.writeln('```\n');
  for (final table in schema.tables.values) {
    out.writeln('## ${_code(table.name)}\n');
    out.writeln(
      'Primary key: ${table.primaryKey.isEmpty ? 'None exported' : table.primaryKey.map(_code).join(', ')}.\n',
    );
    for (final key in table.uniqueKeys) {
      out.writeln('Unique key: ${key.map(_code).join(', ')}.\n');
    }
    for (final constraint in table.constraints) {
      out.writeln('- Table constraint: ${_code(constraint)}');
    }
    if (table.constraints.isNotEmpty) out.writeln();
    out.writeln(
      '| Column | Drift type | Nullable | Key | Constraints / foreign keys |',
    );
    out.writeln('| --- | --- | --- | --- | --- |');
    for (final column in table.columns) {
      final keys = [
        if (table.primaryKey.contains(column.name)) 'PK',
        if (column.foreignKeys.isNotEmpty) 'FK',
      ];
      final constraints = [
        ...column.constraints.map(_cellCode),
        for (final key in column.foreignKeys)
          'References ${_cellCode('${key.table}.${key.column}')}'
              '${key.onUpdate == null ? '' : ' · on update ${_code(key.onUpdate ?? '')}'}'
              '${key.onDelete == null ? '' : ' · on delete ${_code(key.onDelete ?? '')}'}'
              '${key.deferred ? ' · initially deferred' : ''}',
      ];
      out.writeln(
        '| ${_cellCode(column.name)} | ${_cellCode(column.type)} | ${column.nullable ? 'Yes' : 'No'} | '
        '${keys.isEmpty ? '—' : keys.join(', ')} | ${constraints.isEmpty ? '—' : constraints.join('; ')} |',
      );
    }
    out.writeln();
  }
  out.writeln('## Indexes\n');
  if (schema.indexes.isEmpty) {
    out.writeln('No explicit indexes in this export.\n');
  } else {
    out.writeln('| Index | Table | Columns | Unique | SQL |');
    out.writeln('| --- | --- | --- | --- | --- |');
    for (final index in schema.indexes) {
      final sql = index.sql;
      final columns = index.columns
          .map(
            (column) => _cellCode(
              column.order == null
                  ? column.name
                  : '${column.name} ${column.order}',
            ),
          )
          .join(', ');
      out.writeln(
        '| ${_cellCode(index.name)} | ${_cellCode(index.table)} | ${columns.isEmpty ? '—' : columns} | '
        '${index.unique ? 'Yes' : 'No'} | ${sql == null ? '—' : _cellCode(sql)} |',
      );
    }
    out.writeln();
  }
  _references(out, references, byId, commit);
  return out.toString();
}

String _erDiagram(
  DriftSchema schema, {
  required bool condensed,
  required Set<(String, String)> logicalColumns,
}) {
  // Dagre packs disconnected tables across the rank. Put legacy ranks
  // left-to-right so its isolated tables stack vertically on narrow screens.
  final out = StringBuffer('erDiagram\n  direction ${condensed ? 'LR' : 'TB'}');
  final names = {
    for (final (number, name) in schema.tables.keys.indexed)
      name: 'table$number',
  };
  final referencedKeys = {
    for (final table in schema.tables.values)
      for (final column in table.columns)
        for (final key in column.foreignKeys) (key.table, key.column),
    ...logicalColumns,
  };
  for (final table in schema.tables.values) {
    final alias = names[table.name];
    out.write('\n  $alias["${_diagramLabel(table.name)}"]');
    final columns = table.columns.where(
      (column) =>
          !condensed ||
          table.primaryKey.contains(column.name) ||
          column.foreignKeys.isNotEmpty ||
          referencedKeys.contains((table.name, column.name)),
    );
    if (columns.isEmpty) continue;
    out.write(' {');
    for (final column in columns) {
      final keys = [
        if (table.primaryKey.contains(column.name)) 'PK',
        if (column.foreignKeys.isNotEmpty) 'FK',
      ];
      // Mermaid accepts backtick-delimited words in an ER attribute block.
      final name = '`${_diagramWord(column.name)}`';
      out.write(
        '\n    ${column.type} $name${keys.isEmpty ? '' : ' ${keys.join(',')}'}',
      );
    }
    out.write('\n  }');
  }
  for (final table in schema.tables.values) {
    for (final column in table.columns) {
      for (final key in column.foreignKeys) {
        final end = column.nullable ? '|o' : '||';
        final child =
            (table.primaryKey.length == 1 &&
                    table.primaryKey.contains(column.name)) ||
                table.uniqueKeys.any(
                  (unique) =>
                      unique.length == 1 && unique.contains(column.name),
                ) ||
                column.constraints.contains('UNIQUE')
            ? 'o|'
            : 'o{';
        final edge = table.primaryKey.contains(column.name) ? '--' : '..';
        out.write(
          '\n  ${names[key.table]} $end$edge$child ${names[table.name]} : "${_diagramLabel(column.name)}"',
        );
      }
    }
  }
  return out.toString();
}

void _references(
  StringBuffer out,
  Iterable<DatabaseReference> refs,
  Map<String, Database> byId,
  String commit,
) {
  if (refs.isEmpty) return;
  out.writeln('''
## Logical references

Applications and imports can share identities across SQLite databases; these are not database-enforced foreign keys.

| From | To | Status | Evidence |
| --- | --- | --- | --- |''');
  for (final ref in refs) {
    final supportingEvidence = ref.supportingEvidence;
    out.writeln(
      '| ${_endpoint(ref.from, byId)} | ${_endpoint(ref.to, byId)} | ${ref.status.name} | '
      '${ref.note.replaceAll('|', r'\|')} [Source](${githubSourceUrl(commit, ref.evidence)})'
      '${supportingEvidence == null ? '' : ' · [Supporting source](${githubSourceUrl(commit, supportingEvidence)})'} |',
    );
  }
}

String _endpoint(ReferenceEndpoint endpoint, Map<String, Database> byId) {
  final database = byId[endpoint.database];
  if (database == null) {
    throw StateError('Unknown database ${endpoint.database}');
  }
  return '${_databaseLink(database)} · ${_cellCode('${endpoint.table}.${endpoint.column}')}';
}

String _databaseLink(Database database) =>
    '[${database.className}](${database.id}.md)';

// Labels are parsed as Markdown; attributes are plain text inside backticks.
// Mermaid decodes numeric entities after both parsing steps.
final _labelPunctuation = RegExp(r'[^a-zA-Z0-9 ]', unicode: true);
final _wordDelimiters = RegExp(r'''[#%&<>"`\\\r\n\t]''');

String _diagramLabel(String value) => _mermaidEscaped(value, _labelPunctuation);

String _diagramWord(String value) => _mermaidEscaped(value, _wordDelimiters);

String _mermaidEscaped(String value, RegExp reserved) => value.replaceAllMapped(
  reserved,
  (match) => '#${value.substring(match.start, match.end).runes.single};',
);

String _cellCode(String value) => _code(value.replaceAll('|', r'\|'));

String _code(String value) {
  final text = value.replaceAll(RegExp(r'\r\n?|\n'), ' ');
  final ticks = RegExp(r'`+')
      .allMatches(text)
      .fold(
        0,
        (max, match) =>
            match.end - match.start > max ? match.end - match.start : max,
      );
  final fence = '`' * (ticks + 1);
  final needsPadding =
      ticks > 0 ||
      (text.startsWith(' ') && text.endsWith(' ') && text.trim().isNotEmpty);
  return needsPadding ? '$fence $text $fence' : '$fence$text$fence';
}

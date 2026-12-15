import 'dart:convert';

typedef JsonObject = Map<String, Object?>;

typedef DriftColumn = ({
  String name,
  String type,
  bool nullable,
  List<String> constraints,
  List<DriftForeignKey> foreignKeys,
});
typedef DriftForeignKey = ({
  String table,
  String column,
  String? onUpdate,
  String? onDelete,
  bool deferred,
});
typedef DriftTable = ({
  String name,
  List<DriftColumn> columns,
  List<String> primaryKey,
  List<List<String>> uniqueKeys,
  List<String> constraints,
});
typedef DriftIndex = ({
  String name,
  String table,
  bool unique,
  List<({String name, String? order})> columns,
  String? sql,
});

final class DriftSchema {
  final String path;
  final int version;
  final Map<String, DriftTable> tables;
  final List<DriftIndex> indexes;

  DriftSchema._(this.path, this.version, this.tables, this.indexes);

  factory DriftSchema.parse(String path, int version, String text) {
    try {
      final json = jsonDecode(text) as JsonObject;
      final format = (json['_meta'] as JsonObject?)?['version'];
      if (format != '1.3.0') {
        throw FormatException(
          'Unsupported Drift export format "$format"; expected 1.3.0',
        );
      }
      final tables = <String, DriftTable>{};
      final tableIds = <int, String>{};
      final indexData = <JsonObject>[];
      for (final entity in (json['entities'] as List).cast<JsonObject>()) {
        final data = entity['data'] as JsonObject;
        switch (entity['type']) {
          case 'table':
            final name = data['name'] as String;
            final id = entity['id'] as int;
            if (tables.containsKey(name) || tableIds.containsKey(id)) {
              throw FormatException('Duplicate table $name or table ID $id');
            }
            tables[name] = _table(name, data);
            tableIds[id] = name;
          case 'index':
            indexData.add(data);
          default:
            throw FormatException(
              'Unsupported Drift entity "${entity['type']}"',
            );
        }
      }
      for (final table in tables.values) {
        for (final column in table.columns) {
          for (final key in column.foreignKeys) {
            if (tables[key.table]?.columns.any(
                  (column) => column.name == key.column,
                ) !=
                true) {
              throw FormatException(
                'Missing FK target ${key.table}.${key.column}',
              );
            }
          }
        }
      }
      final indexes = <DriftIndex>[];
      for (final data in indexData) {
        final name = data['name'] as String;
        final table = tableIds[data['on']];
        if (table == null) {
          throw FormatException('Unknown table ID for index $name');
        }
        final columns = [
          for (final column
              in (data['columns'] as List? ?? const []).cast<JsonObject>())
            (
              name: column['column'] as String,
              order: column['order_by'] as String?,
            ),
        ];
        final sql = data['sql'] as String?;
        if (sql == null && columns.isEmpty) {
          throw FormatException('No columns for index $name');
        }
        final tableColumns = tables[table]?.columns
            .map((column) => column.name)
            .toSet();
        if (columns.any(
          (column) => tableColumns?.contains(column.name) != true,
        )) {
          throw FormatException('Unknown column for index $name on $table');
        }
        indexes.add((
          name: name,
          table: table,
          unique: data['unique'] as bool,
          columns: columns,
          sql: sql,
        ));
      }
      return DriftSchema._(
        path,
        version,
        Map.unmodifiable(tables),
        List.unmodifiable(indexes),
      );
    } on FormatException catch (error) {
      throw FormatException('$path: ${error.message}');
    } on TypeError catch (error) {
      throw FormatException('$path: malformed Drift export ($error)');
    }
  }
}

DriftTable _table(String name, JsonObject data) {
  final columns = (data['columns'] as List)
      .cast<JsonObject>()
      .map(_column)
      .toList();
  final names = columns.map((column) => column.name).toSet();
  final primaryKey = data.containsKey('explicit_pk')
      ? (data['explicit_pk'] as List).cast<String>()
      : [
          for (final column in columns)
            if (column.constraints.any(
              (constraint) => RegExp(
                r'\bPRIMARY KEY\b',
                caseSensitive: false,
              ).hasMatch(constraint),
            ))
              column.name,
        ];
  final uniqueKeys = [
    for (final key in data['unique_keys'] as List? ?? const [])
      (key as List).cast<String>(),
  ];
  if (names.length != columns.length ||
      !names.containsAll(primaryKey) ||
      uniqueKeys.any((key) => !names.containsAll(key))) {
    throw FormatException('Invalid column or key in table $name');
  }
  return (
    name: name,
    columns: columns,
    primaryKey: primaryKey,
    uniqueKeys: uniqueKeys,
    constraints: (data['constraints'] as List).cast<String>(),
  );
}

DriftColumn _column(JsonObject data) {
  final name = data['name'] as String;
  final constraints = <String>{
    if (data['customConstraints'] case final String constraint)
      constraint
    else if ((data['dialectAwareDefaultConstraints']
                as JsonObject?)?['sqlite'] ??
            data['defaultConstraints']
        case final String constraint)
      constraint,
    if (data['default_dart'] case final String value)
      'SQL default (Dart expression): $value',
    if (data['default_client_dart'] case final String value)
      'Client default: $value',
  };
  final foreignKeys = <DriftForeignKey>[];
  for (final feature in data['dsl_features'] as List) {
    switch (feature) {
      case 'auto-increment':
        constraints.add('PRIMARY KEY AUTOINCREMENT');
      case 'unique':
        constraints.add('UNIQUE');
      case {'allowed-lengths': final JsonObject limits}:
        constraints.add(
          'Length: ${limits['min'] ?? 'unbounded'} to ${limits['max'] ?? 'unbounded'}',
        );
      case {'foreign_key': final JsonObject key}:
        final target = key['to'] as JsonObject;
        foreignKeys.add((
          table: target['table'] as String,
          column: target['column'] as String,
          onUpdate: key['on_update'] as String?,
          onDelete: key['on_delete'] as String?,
          deferred: key['initially_deferred'] as bool,
        ));
      default:
        throw FormatException('Unknown column feature on $name: $feature');
    }
  }
  return (
    name: name,
    type: data['moor_type'] as String,
    nullable: data['nullable'] as bool,
    constraints: constraints.toList(),
    foreignKeys: foreignKeys,
  );
}

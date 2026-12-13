import 'dart:convert';
import 'dart:io';

import 'package:bull_docs_site/src/book_source.dart';
import 'package:bull_docs_site/src/database_catalog.dart';
import 'package:bull_docs_site/src/database_chapters.dart';
import 'package:bull_docs_site/src/drift_schema.dart';
import 'package:bull_docs_site/src/git_snapshot.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'support.dart';

const _secrets =
    'packages/secrets/lib/src/data/schemas/secrets_database/drift_schema_v1.json';
const _boltz =
    'packages/swaps/lib/src/data/db/schemas/boltz_swaps_database/drift_schema_v1.json';
const _legacy =
    'packages/legacy_storage/lib/src/app_database/schemas/bull_database/drift_schema_v16.json';

String _fixture(String path) =>
    File(p.join('..', '..', path)).readAsStringSync();

void main() {
  late TestRepo repo;
  late Directory temp;
  const owner = 'packages/example/lib/example.dart';
  const directory = 'packages/example/lib/schemas/example';
  const entry = {
    'id': 'example',
    'class': 'ExampleDatabase',
    'source': owner,
    'exports': directory,
    'group': 'Tests',
    'encrypted': false,
    'devicePath': 'documents/example.sqlite',
    'cutover': 'none',
  };

  void manifest({
    List<Map<String, Object?>> databases = const [entry],
    List<Map<String, String>> references = const [],
  }) {
    repo.file(
      databaseManifest,
      jsonEncode({'databases': databases, 'references': references}),
    );
  }

  Future<DatabaseCatalog> read() async {
    final committed = repo.commit();
    final snapshot = GitSnapshot.read(repo.directory.path, committed);
    return withGitBlobs(
      repo.directory.path,
      snapshot,
      (blobs) => DatabaseCatalog.read(snapshot, blobs),
    );
  }

  Matcher errorWith(String text) => throwsA(
    isA<FormatException>().having(
      (error) => error.message,
      'message',
      contains(text),
    ),
  );

  setUp(() {
    temp = Directory.systemTemp.createTempSync('bull_database_test-');
    addTearDown(() => temp.deleteSync(recursive: true));
    repo = TestRepo(Directory(p.join(temp.path, 'repo')));
    repo.file('README.md', '# Fixture');
    repo.file(
      'packages/example/pubspec.yaml',
      'name: "actual_owner" # not the folder name\n',
    );
    repo.file(owner, '''
/* @DriftDatabase() class CommentedDatabase {} */
const ignored = '@DriftDatabase() class QuotedDatabase {}';

@drift.DriftDatabase(tables: [First, Second])
@Deprecated('example')
final class ExampleDatabase {}
''');
    manifest();
  });

  test(
    'parses composite keys, a Secrets FK, and legacy indexes from real exports',
    () {
      final boltz = DriftSchema.parse(_boltz, 1, _fixture(_boltz));
      expect(boltz.tables['swaps']?.primaryKey, ['network', 'id']);
      expect(
        boltz.tables['swaps']?.columns.first.constraints,
        contains('Length: 12 to 12'),
      );

      final secrets = DriftSchema.parse(_secrets, 1, _fixture(_secrets));
      final members = secrets.tables['view_members'];
      expect(members?.primaryKey, ['view_id', 'member']);
      expect(members?.columns.first.foreignKeys.single, (
        table: 'views',
        column: 'id',
        onDelete: 'cascade',
        onUpdate: null,
        deferred: false,
      ));

      final legacy = DriftSchema.parse(_legacy, 16, _fixture(_legacy));
      expect(legacy.tables, hasLength(17));
      expect(
        legacy.tables.values.expand((table) => table.columns),
        hasLength(189),
      );
      expect(legacy.tables['settings']?.primaryKey, ['id']);
      expect(legacy.indexes, hasLength(7));
      final index = legacy.indexes.singleWhere(
        (index) => index.name == 'order_swaps_request_id',
      );
      expect(index.table, 'order_swaps');
      expect(index.columns, [(name: 'request_id', order: null)]);
      expect(index.unique, isTrue);
      expect(index.sql, isNull);
    },
  );

  test(
    'selects the latest numeric version and derives the owner from pubspec',
    () async {
      repo.file(
        '$directory/drift_schema_v9.json',
        _fixture(_boltz).replaceFirst('1.3.0', '1.2.0'),
      );
      repo.file('$directory/drift_schema_v10.json', _fixture(_secrets));
      repo.file(
        'packages/example/test/ignored.dart',
        '@DriftDatabase() class TestDatabase {}',
      );
      repo.file(
        'packages/example/lib/generated/ignored.dart',
        '@DriftDatabase() class GeneratedDatabase {}',
      );
      final catalog = await read();
      expect(catalog.databases.single.package, 'actual_owner');
      expect(catalog.databases.single.schema?.version, 10);
      expect(catalog.databases.single.schema?.tables.keys, contains('wallets'));
    },
  );

  test('rejects an unknown format in the selected export', () async {
    repo.file(
      '$directory/drift_schema_v1.json',
      _fixture(_secrets).replaceFirst('1.3.0', '2.0.0'),
    );
    await expectLater(
      read(),
      errorWith(
        '$directory/drift_schema_v1.json: Unsupported Drift export format "2.0.0"',
      ),
    );
  });

  test('rejects a new production database even if it has no export', () async {
    repo.file('$directory/drift_schema_v1.json', _fixture(_secrets));
    repo.file(
      'features/other/lib/new.dart',
      '@DriftDatabase(tables: []) final class NewDatabase {}',
    );
    await expectLater(
      read(),
      errorWith('features/other/lib/new.dart: NewDatabase is not declared'),
    );
  });

  test('rejects a declared class that is not the annotated class', () async {
    manifest(
      databases: [
        {...entry, 'class': 'MissingDatabase'},
      ],
    );
    await expectLater(read(), errorWith('declared class MissingDatabase'));
  });

  test('rejects a declared database without an export', () async {
    await expectLater(
      read(),
      errorWith('no committed exports for ExampleDatabase'),
    );
  });

  test('rejects an undeclared export directory', () async {
    repo.file('$directory/drift_schema_v1.json', _fixture(_secrets));
    repo.file('lib/schemas/unowned/drift_schema_v1.json', _fixture(_boltz));
    await expectLater(
      read(),
      errorWith('Undeclared Drift export directory: lib/schemas/unowned'),
    );
  });

  test('rejects either missing logical endpoint before rendering', () async {
    repo.file('$directory/drift_schema_v1.json', _fixture(_secrets));
    for (final key in ['from', 'to']) {
      manifest(
        references: [
          {
            'from': 'example.wallets.id',
            'to': 'example.view_members.view_id',
            key: 'example.wallets.missing',
            'evidence': owner,
            'status': 'inferred',
            'note': 'Fixture',
          },
        ],
      );
      await expectLater(
        read(),
        errorWith(
          'Unknown logical reference endpoint "example.wallets.missing"',
        ),
      );
    }
  });

  test('rejects missing evidence after validating the two endpoints', () async {
    repo.file('$directory/drift_schema_v1.json', _fixture(_secrets));
    const other = 'packages/example/lib/other.dart';
    const otherDirectory = 'packages/example/lib/schemas/other';
    repo.file(other, '@DriftDatabase() class OtherDatabase {}');
    repo.file('$otherDirectory/drift_schema_v1.json', _fixture(_boltz));
    manifest(
      databases: [
        entry,
        {
          ...entry,
          'id': 'other',
          'class': 'OtherDatabase',
          'source': other,
          'exports': otherDirectory,
        },
      ],
      references: [
        {
          'from': 'example.wallets.id',
          'to': 'other.swaps.id',
          'evidence': 'missing.dart',
          'status': 'inferred',
          'note': 'Fixture',
        },
      ],
    );
    await expectLater(
      read(),
      errorWith('Missing evidence file "missing.dart"'),
    );
  });

  test(
    'renders deterministic staged chapters and reserves their namespace',
    () async {
      repo.file('$directory/drift_schema_v1.json', _fixture(_secrets));
      final catalog = await read();
      final sha = repo.git(['rev-parse', 'HEAD']);
      final generated = renderDatabaseChapters(catalog, sha).toList();
      expect(renderDatabaseChapters(catalog, sha).toList(), generated);
      expect(
        generated.first.markdown,
        contains('[ExampleDatabase](example.md)'),
      );
      expect(
        generated.last.markdown,
        allOf(
          contains('Primary key: `view_id`, `member`.'),
          contains('References `views.id` · on delete `cascade`'),
          contains('```mermaid\nerDiagram'),
          contains('/blob/$sha/$owner'),
        ),
      );
      final chapters = ChapterCatalog.read(
        GitSnapshot.read(repo.directory.path, sha),
        generated,
      );
      expect(chapters.paths.values, [
        'index.html',
        'database-schemas/index.html',
        'database-schemas/example.html',
      ]);
      repo.file('database-schemas/future.md', '# Collision');
      expect(
        () => ChapterCatalog.read(
          GitSnapshot.read(repo.directory.path, repo.commit()),
          generated,
        ),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('is reserved'),
          ),
        ),
      );
    },
  );
}

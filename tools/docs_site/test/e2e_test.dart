@Tags(['e2e'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:bull_docs_site/bull_docs_site.dart';
import 'package:bull_docs_site/src/database_catalog.dart';
import 'package:bull_docs_site/src/flutter_catalog.dart';
import 'package:bull_docs_site/src/flutter_surfaces.dart';
import 'package:bull_docs_site/src/git_snapshot.dart';
import 'package:bull_docs_site/src/site_html.dart';
import 'package:html/parser.dart' as html;
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'support.dart';

const _prefix = '/bullbitcoin-mobile/';

void main() {
  final source = Directory(
    p.normalize(p.join(Directory.current.path, '../..')),
  );
  late Directory temp;
  setUp(() {
    temp = Directory.systemTemp.createTempSync('bull_docs_e2e-');
    addTearDown(() => temp.deleteSync(recursive: true));
  });

  test('builds and indexes the selected Bull Bitcoin repository commit', () async {
    final out = p.join(temp.path, 'full');
    final stats = await buildDocsSite(
      repoRoot: source.path,
      outDir: out,
      sha: Platform.environment['DOCS_SITE_SHA'],
    );
    expect(File(p.join(out, 'atlas/index.html')).existsSync(), isFalse);
    expect(
      File(p.join(out, 'index.html')).readAsStringSync(),
      isNot(contains('bull-flutter-surfaces')),
    );
    final index = jsonDecode(
      File(p.join(out, 'pagefind/pagefind-entry.json')).readAsStringSync(),
    );
    expect(index['languages']['en']['page_count'], stats.markdownFiles + 1);
    expect(stats.markdownFiles, greaterThan(50));
    expect(stats.htmlPages, stats.markdownFiles + 4);
    expect(File(p.join(out, 'docs/print.html')).existsSync(), isFalse);
    final workspace = File(p.join(out, 'docs/WORKSPACE.html'))
        .readAsStringSync();
    expect(workspace, contains('bull-mermaid-code'));
    expect(
      workspace,
      matches(r'<script src="theme/js/mermaid-[^"]+\.min\.js"'),
    );
    expect(
      workspace,
      matches(r'<script src="theme/js/bull-mermaid-[^"]+\.js"'),
    );
    final schemas = p.join(out, 'docs/database-schemas');
    final overview = html.parse(
      File(p.join(schemas, 'index.html')).readAsStringSync(),
    );
    expect(
      overview
          .querySelectorAll('main tbody a[href]')
          .where((link) => link.parent?.parent?.children.length == 3),
      hasLength(14),
    );
    expect(
      overview.querySelector('main')?.text,
      contains('No export (disposable cache)'),
    );
    expect(
      overview.querySelector('main code.bull-mermaid-code')?.text,
      startsWith('flowchart LR'),
    );
    final legacy = html.parse(
      File(p.join(schemas, 'legacy.html')).readAsStringSync(),
    );
    expect(
      legacy.querySelectorAll('main table').length,
      greaterThanOrEqualTo(18),
    );
    expect(
      legacy.querySelector('main code.bull-mermaid-code')?.text,
      startsWith('erDiagram'),
    );
    final payjoin = html.parse(
      File(p.join(schemas, 'payjoin.html')).readAsStringSync(),
    );
    final links = payjoin
        .querySelectorAll('main a[href]')
        .map((link) => link.attributes['href']);
    const sourcePath = 'packages/bull_payjoin/lib/src/data';
    final github =
        'https://github.com/SatoshiPortal/bullbitcoin-mobile/blob/${stats.sha}/$sourcePath';
    expect(
      links,
      containsAll([
        '$github/payjoin_database.dart',
        '$github/schemas/payjoin_database/drift_schema_v3.json',
        'index.html',
      ]),
    );
    // Pagefind v1.6.0 writes gzip-compressed page records, prefixed by its
    // format marker. Verify the exact page rather than relying on the count.
    final fragments = Directory(p.join(out, 'pagefind', 'fragment'))
        .listSync()
        .whereType<File>()
        .where((file) => file.path.endsWith('.pf_fragment'));
    final indexedUrls = fragments.map((file) {
      final payload = utf8.decode(gzip.decode(file.readAsBytesSync()));
      return jsonDecode(payload.substring('pagefind_dcd'.length))['url'];
    });
    expect(indexedUrls, contains('/docs/database-schemas/payjoin.html'));
    final recoverbull = html.parse(
      File(p.join(schemas, 'recoverbull.html')).readAsStringSync(),
    );
    final supportingEvidence = recoverbull
        .querySelectorAll('main a[href]')
        .where((link) => link.text == 'Supporting source');
    expect(
      supportingEvidence.single.attributes['href'],
      'https://github.com/SatoshiPortal/bullbitcoin-mobile/blob/${stats.sha}/packages/secrets/lib/src/data/inventory_import.dart',
    );
    expect((HtmlSite(Directory(out), _prefix)..check()).errors, isEmpty);
    // ignore: avoid_print
    print(
      '${stats.sha}: ${stats.markdownFiles} chapters, ${stats.htmlPages} HTML pages, '
      '${stats.stagedImages} images, ${stats.rewrittenGithubLinks} GitHub links, '
      '${index['languages']['en']['page_count']} indexed, 0 broken local links.',
    );
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('includes both catalogues in Pagefind and excludes their Flutter shells', () async {
    final snapshot = GitSnapshot.read(
      source.path,
      Platform.environment['DOCS_SITE_SHA'] ?? 'HEAD',
    );
    final catalogue = await withGitBlobs(
      source.path,
      snapshot,
      FlutterCatalog.read,
    );
    final bundle = Directory(p.join(temp.path, 'flutter'));
    write(bundle, 'sha.txt', snapshot.commit);
    for (final surface in surfacePaths.keys) {
      write(
        bundle,
        '$surface/index.html',
        '<base href="$_prefix$surface/${snapshot.commit}/"><script src="flutter_bootstrap.js"></script>'
            '<main>Unindexed Flutter shell</main>',
      );
      write(bundle, '$surface/flutter_bootstrap.js', '');
      write(bundle, '$surface/main.dart.js', '');
    }
    final out = p.join(temp.path, 'complete');
    final stats = await buildDocsSite(
      repoRoot: source.path,
      outDir: out,
      sha: snapshot.commit,
      flutterBundleDir: bundle.path,
    );
    expect(
      File(p.join(out, 'index.html')).readAsStringSync(),
      contains('bull-flutter-surfaces'),
    );
    expect(
      stats.htmlPages,
      stats.markdownFiles + 8 + catalogue.atlas.length + catalogue.cases.length,
    );
    final urls = Directory(p.join(out, 'pagefind', 'fragment'))
        .listSync()
        .whereType<File>()
        .where((file) => file.path.endsWith('.pf_fragment'))
        .map(
          (file) => jsonDecode(
            utf8
                .decode(gzip.decode(file.readAsBytesSync()))
                .substring('pagefind_dcd'.length),
          ) as Map<String, dynamic>,
        );
    expect(
      urls.where(
        (item) => (item['url'] as String).startsWith('/explore/atlas/'),
      ),
      hasLength(catalogue.atlas.length),
    );
    expect(
      urls.where(
        (item) => (item['url'] as String).startsWith('/explore/catalogue/'),
      ),
      hasLength(catalogue.cases.length),
    );
    expect(
      urls.where(
        (item) =>
            (item['url'] as String).startsWith('/atlas/') ||
            (item['url'] as String).startsWith('/catalogue/'),
      ),
      isEmpty,
    );
    expect(
      urls.any(
        (item) => (item['content'] as String).contains('Bitcoin receive'),
      ),
      isTrue,
    );
    expect(
      catalogue.widgetbookPaths,
      containsAll([
        'pages/receive/bitcoin-receive',
        'bullstatusblock/connection-states',
        'animations/recoverbull/bullrecoverbullvault/live',
      ]),
    );
    final catalogueCards = Directory(p.join(out, 'explore/catalogue'))
        .listSync()
        .whereType<File>()
        .map((file) => html.parse(file.readAsStringSync()));
    final receive = catalogueCards.singleWhere(
      (card) =>
          card.querySelector('main h1')?.text ==
          'Pages / Receive / Bitcoin receive',
    );
    expect(
      receive.querySelector('main a')?.attributes['href'],
      '${_prefix}catalogue/#/?path=pages%2Freceive%2Fbitcoin-receive',
    );
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('disables includes and serves fixture links under the Pages prefix', () async {
    final repo = TestRepo(Directory(p.join(temp.path, 'repo')));
    const sqlTable = '**table** | `quoted` <&>';
    const sqlColumns = ['a-b', 'a_b', '9 | `q` #<>&"%\\', r'backslash\|pipe'];
    const exports = 'lib/schemas/punctuation';
    repo.file('pubspec.yaml', 'name: docs_fixture\n');
    repo.file(
      'lib/punctuation.dart',
      '@DriftDatabase() class PunctuationDatabase {}',
    );
    repo.file(
      databaseManifest,
      jsonEncode({
        'databases': [
          {
            'id': 'punctuation',
            'class': 'PunctuationDatabase',
            'source': 'lib/punctuation.dart',
            'exports': exports,
            'group': 'Fixture',
            'encrypted': false,
            'devicePath': 'documents/punctuation.sqlite',
            'cutover': 'none',
          },
        ],
        'references': [],
      }),
    );
    repo.file(
      '$exports/drift_schema_v1.json',
      jsonEncode({
        '_meta': {'version': '1.3.0'},
        'entities': [
          {
            'id': 0,
            'type': 'table',
            'data': {
              'name': sqlTable,
              'explicit_pk': ['a-b'],
              'constraints': [],
              'columns': [
                for (final name in sqlColumns)
                  {
                    'name': name,
                    'moor_type': 'string',
                    'nullable': false,
                    'dsl_features': [],
                  },
              ],
            },
          },
        ],
      }),
    );
    // The source commit, not the test runner's checkout, supplies these bytes.
    final sourceRevision = Platform.environment['DOCS_SITE_SHA'] ?? 'HEAD';
    for (final path in [
      for (final name in [
        'bull.css',
        'nav.js',
        'bull-mermaid.js',
        'NOTICE.txt',
      ])
        'tools/docs_site/assets/$name',
      for (final name in ['BebasNeue-Regular.ttf', 'GolosText.ttf'])
        'assets/fonts/$name',
    ]) {
      final result = Process.runSync(
        'git',
        ['show', '$sourceRevision:$path'],
        workingDirectory: source.path,
        stdoutEncoding: null,
      );
      expect(result.exitCode, 0, reason: result.stderr.toString());
      repo.file(path, '').writeAsBytesSync(result.stdout as List<int>);
    }
    repo.file('README.md', '''
# Fixture

{{#include included.md}}

```
{{#include included.md}}
```

[Nested](/nested/Guide%20with%20space.html?mode=test#target)
''');
    repo.file(
      'included.md',
      '# Include witness must not appear on the home page',
    );
    repo.file('nested/Guide with space.md', '''
# Target

[Back](../README.md#fixture)

![Allowlisted](a%20b.png)

![Code](example.dart)

```mermaid
graph TD
  A --> B
```
''');
    final image = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aF1sAAAAASUVORK5CYII=',
    );
    repo.file('nested/a b.png', '').writeAsBytesSync(image);
    repo.file('nested/example.dart', 'void main() {}');
    Link(p.join(repo.directory.path, 'alias.png')).createSync('nested/a b.png');
    final selected = repo.commit();
    repo.file('README.md', '# Working tree must not leak');
    repo.file('nested/private.png', 'untracked');
    final out = p.join(temp.path, 'fixture');
    final stats = await buildDocsSite(
      repoRoot: repo.directory.path,
      outDir: out,
      sha: selected,
    );
    expect(stats.stagedImages, 1);
    expect(stats.markdownFiles, 5);
    expect(File(p.join(out, 'docs/nested/example.dart')).existsSync(), isFalse);
    expect(File(p.join(out, 'docs/nested/private.png')).existsSync(), isFalse);
    expect(File(p.join(out, 'docs/alias.png')).existsSync(), isFalse);

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      final url = request.uri.path;
      if (url.startsWith(_prefix)) {
        final relative = Uri.decodeComponent(url.substring(_prefix.length));
        final file = File(
          p.join(
            out,
            relative.endsWith('/') ? '${relative}index.html' : relative,
          ),
        );
        if (p.isWithin(out, p.normalize(file.path)) && await file.exists()) {
          await request.response.addStream(file.openRead());
          await request.response.close();
          return;
        }
      }
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
    });
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final origin = Uri(
      scheme: 'http',
      host: server.address.address,
      port: server.port,
    );
    Future<List<int>> get(Uri url) async {
      final response = await (await client.getUrl(url)).close();
      expect(response.statusCode, HttpStatus.ok, reason: '$url');
      return response.expand((chunk) => chunk).toList();
    }

    final homeUrl = origin.resolve('${_prefix}docs/');
    final homeBytes = await get(homeUrl);
    final home = html.parse(utf8.decode(homeBytes));
    final main = home.querySelector('main');
    expect(main?.querySelector('p')?.text, '{{#include included.md}}');
    expect(
      main?.querySelector('pre code')?.text.trim(),
      '{{#include included.md}}',
    );
    expect(main?.text, isNot(contains('Include witness')));
    expect(main?.text, isNot(contains('Working tree')));
    final nestedUrl = homeUrl.resolve(
      main?.querySelector('a[href*="mode"]')?.attributes['href'] ?? '',
    );
    expect(
      nestedUrl.toString(),
      '${origin.toString()}${_prefix}docs/nested/Guide%20with%20space.html?mode=test#target',
    );
    final nested = html.parse(utf8.decode(await get(nestedUrl)));
    expect(nested.querySelector('main h1')?.id, 'target');
    final imageUrl = nestedUrl.resolve(
      nested.querySelector('main img')?.attributes['src'] ?? '',
    );
    expect(await get(imageUrl), image);
    expect(
      nested.querySelector('a[href*="example.dart"]')?.attributes['href'],
      'https://github.com/SatoshiPortal/bullbitcoin-mobile/blob/$selected/nested/example.dart',
    );
    final back = nestedUrl.resolve(
      nested.querySelector('main a[href*="fixture"]')?.attributes['href'] ?? '',
    );
    expect(back.path, '${_prefix}docs/index.html');
    final schemaPage = html.parse(
      utf8.decode(
        await get(homeUrl.resolve('database-schemas/punctuation.html')),
      ),
    );
    expect(schemaPage.querySelector('main h2 code')?.text, sqlTable);
    expect(
      schemaPage
          .querySelectorAll('main tbody tr td:first-child')
          .map((cell) => cell.text),
      sqlColumns,
    );
    expect(
      schemaPage.querySelector('main code.bull-mermaid-code')?.text,
      allOf(
        contains(
          'table0["#42;#42;table#42;#42; #124; #96;quoted#96; #60;#38;#62;"]',
        ),
        contains('string `a-b` PK'),
        contains('string `a_b`'),
        contains('string `9 | #96;q#96; #35;#60;#62;#38;#34;#37;#92;`'),
      ),
    );
    expect((HtmlSite(Directory(out), _prefix)..check()).errors, isEmpty);

    const lossyLink = 'nested/Guide%20with%20space.md?q=1#target';
    repo.file(
      'README.md',
      '# Fixture\n\n[Would silently lose data]($lossyLink)',
    );
    await expectLater(
      buildDocsSite(
        repoRoot: repo.directory.path,
        outDir: out,
        sha: repo.commit(),
      ),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          allOf(contains('README.md'), contains(lossyLink)),
        ),
      ),
    );
    expect(await get(homeUrl), homeBytes);

    repo.file('README.md', '[Missing](not-committed.png)');
    await expectLater(
      buildDocsSite(
        repoRoot: repo.directory.path,
        outDir: out,
        sha: repo.commit(),
      ),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('not-committed.png'),
        ),
      ),
    );
    expect(await get(homeUrl), homeBytes);
  }, timeout: const Timeout(Duration(minutes: 5)));
}

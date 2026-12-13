import 'dart:io';

import 'package:bull_docs_site/src/book_source.dart';
import 'package:bull_docs_site/src/git_snapshot.dart';
import 'package:bull_docs_site/src/pinned_tools.dart';
import 'package:bull_docs_site/src/site_html.dart';
import 'package:bull_docs_site/src/site_output.dart';
import 'package:html/parser.dart' as html;
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late Directory temp;
  setUp(() {
    temp = Directory.systemTemp.createTempSync('bull_docs_test-');
    addTearDown(() => temp.deleteSync(recursive: true));
  });

  test('only selected Git tree blobs are staged, byte for byte', () async {
    final repo = TestRepo(Directory(p.join(temp.path, 'repo')));
    final readme = repo.file(
      'README.md',
      '# Committed\n{{#include witness}}\n',
    );
    repo.file('SUMMARY.md', '# Untrusted summary');
    repo.file('chapter/With space.md', '# Chapter');
    final binary = repo.file('image.png', '');
    final bytes = List<int>.generate(100003, (i) => i % 256);
    binary.writeAsBytesSync(bytes);
    Link(p.join(repo.directory.path, 'alias.md')).createSync('README.md');
    Link(p.join(repo.directory.path, 'alias.png')).createSync('image.png');
    final selected = repo.commit();
    readme.writeAsStringSync('# Newer commit');
    repo.commit();
    readme.writeAsStringSync('# Dirty checkout');
    binary.deleteSync();
    repo.file('untracked.md', '# Untracked');

    final snapshot = GitSnapshot.read(
      repo.directory.path,
      selected.substring(0, 12),
    );
    expect(snapshot.commit, selected);
    expect(
      snapshot.blobs.keys,
      unorderedEquals([
        'README.md',
        'SUMMARY.md',
        'chapter/With space.md',
        'image.png',
      ]),
    );
    final chapters = chapterPaths(snapshot);
    expect(chapters, {
      'README.md': 'index.html',
      'chapter/With space.md': 'chapter/With space.html',
    });
    final book = Directory(p.join(temp.path, 'book'));
    await withGitBlobs(repo.directory.path, snapshot, (blobs) async {
      await stageBook(
        book: book,
        chapters: chapters,
        blobs: blobs,
        basePath: '/manual/',
      );
      final recovered = p.join(temp.path, 'binary');
      await blobs.write('image.png', recovered);
      expect(File(recovered).readAsBytesSync(), bytes);
      await expectLater(blobs.write('alias.png', recovered), throwsStateError);
      await expectLater(
        blobs.write('untracked.md', recovered),
        throwsStateError,
      );
    });
    expect(
      File(p.join(book.path, 'src/index.md')).readAsStringSync(),
      '# Committed\n{{#include witness}}\n',
    );
    final summary = File(p.join(book.path, 'src/SUMMARY.md'))
        .readAsStringSync();
    expect(summary, contains('chapter/With%20space.md'));
    expect(summary, isNot(contains('Untrusted')));
  });

  test('rewrites DOM chapter links without treating generated assets as repository paths', () {
    final repo = TestRepo(Directory(p.join(temp.path, 'repo')));
    repo.file('README.md', '# Root');
    repo.file('nested/README.md', '# Part');
    repo.file('nested/example.dart', 'void main() {}');
    repo.file('nested/a b.PNG', 'image test');
    final sha = repo.commit();
    repo.file('scratch.png', 'untracked');
    final snapshot = GitSnapshot.read(repo.directory.path, 'HEAD');
    final page = html.parse('''
<link rel="stylesheet" href="generated.css">
<main>
  <a id="chapter" href="/README.html?with=a%20b&amp;lang=en#root">chapter</a>
  <a id="folder" href="/nested/?q=1#frag">folder</a>
  <img id="image" src="a%20b.PNG" alt="picture">
  <img src="example.dart?q=1#frag" alt="source code">
  <img src="/scratch.png" alt="not published">
  <code class="language-mermaid">graph TD</code>
</main>
''');
    final links = ChapterLinks(snapshot, chapterPaths(snapshot), '/manual/')
      ..rewrite(page, 'nested/README.md', 'nested/README.html');
    expect(
      page.querySelector('#chapter')?.attributes['href'],
      '/manual/docs/index.html?with=a%20b&lang=en#root',
    );
    expect(
      page.querySelector('#folder')?.attributes['href'],
      'https://github.com/SatoshiPortal/bullbitcoin-mobile/tree/$sha/nested?q=1#frag',
    );
    expect(page.querySelector('a[href*="example.dart"]')?.text, 'source code');
    expect(
      page.querySelector('a[href*="example.dart"]')?.attributes['href'],
      'https://github.com/SatoshiPortal/bullbitcoin-mobile/blob/$sha/nested/example.dart?q=1#frag',
    );
    expect(page.querySelector('#image')?.attributes['src'], 'a%20b.PNG');
    expect(page.querySelector('link')?.attributes['href'], 'generated.css');
    expect(page.querySelector('code')?.classes, contains('bull-mermaid-code'));
    expect(links.images, {'nested/a b.PNG'});
    expect(links.missing, [contains('/scratch.png')]);
  });

  test(
    'checks real IDs under the 404 base and preserves query and fragment',
    () {
      write(temp, 'docs/404.html', '''
<base href="/manual/docs/"><script src="runtime.js"></script>
<a href="nested/?v=2&amp;q=x#-title">Heading</a>
<a href="nested/index.html?test=1#not-an-id">Missing heading</a>
''');
      write(temp, 'docs/runtime.js', '');
      write(temp, 'docs/nested/index.html', '''
<h1 id=title>Title</h1>
<!-- <h2 id=not-an-id>Not here</h2> -->
<meta name=not-an-id><a name=not-an-id></a>
''');
      final site = HtmlSite(temp, '/manual/')..check(alignHeadings: true);
      expect(site.errors, [contains('no ID "not-an-id"')]);
      expect(
        site.pages['docs/404.html']?.querySelector('a')?.attributes['href'],
        'nested/?v=2&q=x#title',
      );
    },
  );

  test(
    'refuses an unmarked output, a symlink marker and a symlink ancestor',
    () async {
      final out = Directory(p.join(temp.path, 'out'))..createSync();
      final witness = write(out, 'untouched', 'keep');
      final repo = p.join(temp.path, 'repo');
      Future<void> tryPublish(String path) => publishSite(
        out: path,
        repo: repo,
        build: (_, _) async => fail('must not stage'),
      );
      await expectLater(tryPublish(out.path), throwsStateError);
      Link(p.join(out.path, siteMarker)).createSync(witness.path);
      await expectLater(tryPublish(out.path), throwsStateError);
      final alias = Link(p.join(temp.path, 'alias'))..createSync(out.path);
      await expectLater(
        tryPublish(p.join(alias.path, 'child')),
        throwsStateError,
      );
      expect(witness.readAsStringSync(), 'keep');
    },
  );

  test(
    'failed build and late publication refusal retain the old site',
    () async {
      final path = p.join(temp.path, 'out');
      final repo = p.join(temp.path, 'repo');
      await publishSite(
        out: path,
        repo: repo,
        build: (_, site) async => write(site, 'old', 'keep'),
      );
      final old = File(p.join(path, 'old'));
      await expectLater(
        publishSite(
          out: path,
          repo: repo,
          build: (_, site) async {
            write(site, 'new', 'never published');
            throw StateError('Page validation failed');
          },
        ),
        throwsStateError,
      );
      expect(old.readAsStringSync(), 'keep');
      final marker = File(p.join(path, siteMarker));
      await expectLater(
        publishSite(
          out: path,
          repo: repo,
          build: (_, site) async {
            write(site, 'new', 'never published');
            marker.deleteSync(); // Ownership changed during the build.
          },
        ),
        throwsStateError,
      );
      expect(old.readAsStringSync(), 'keep');
      expect(File(p.join(path, 'new')).existsSync(), isFalse);
      expect(temp.listSync().map((entry) => p.basename(entry.path)), ['out']);
    },
  );

  test(
    'exchanges directories and unlinks old symlinks without following them',
    () async {
      final out = p.join(temp.path, 'out');
      final repo = p.join(temp.path, 'repo');
      final target = Directory(p.join(temp.path, 'target'))..createSync();
      final witness = write(target, 'witness', 'outside');
      await publishSite(
        out: out,
        repo: repo,
        build: (_, site) async {
          Link(p.join(site.path, 'alias')).createSync(target.path);
          write(site, 'old', 'discard');
        },
      );
      await publishSite(
        out: out,
        repo: repo,
        build: (_, site) async {
          expect(File(p.join(out, 'old')).readAsStringSync(), 'discard');
          write(site, 'new', 'publish');
        },
      );
      expect(
        FileSystemEntity.typeSync(out, followLinks: false),
        FileSystemEntityType.directory,
      );
      expect(witness.readAsStringSync(), 'outside');
      expect(File(p.join(out, 'old')).existsSync(), isFalse);
      expect(File(p.join(out, 'new')).readAsStringSync(), 'publish');
    },
  );

  test(
    'never uses a tampered cached binary; re-extracts from a verified archive',
    () async {
      final original = write(temp, 'tool', 'verified binary bytes');
      final archive = File(p.join(temp.path, 'downloads/tool.tar.gz'));
      archive.parent.createSync();
      run('tar', ['-czf', archive.path, '-C', temp.path, 'tool']);
      final pin = PinnedAsset(
        name: 'tool',
        version: '0',
        url: 'not-a-network-url',
        archiveFilename: 'tool.tar.gz',
        sha256Hex: await computeFileSha256(archive),
        binaryName: 'tool',
        binarySha256Hex: await computeFileSha256(original),
      );
      final cached = write(temp, 'bin/tool-0/tool', 'tampered');
      final verified = await ensurePinnedAsset(pin, cacheDir: temp.path);
      expect(verified, cached.path);
      expect(cached.readAsBytesSync(), original.readAsBytesSync());
    },
  );
}

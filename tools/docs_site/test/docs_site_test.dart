import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:bull_docs_site/src/book_source.dart';
import 'package:bull_docs_site/src/git_snapshot.dart';
import 'package:bull_docs_site/src/linux_publication.dart';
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
        chapters: ChapterCatalog.read(snapshot, const []),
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

  test('refuses a tracked HTML file that masks a chapter link', () {
    final repo = TestRepo(Directory(p.join(temp.path, 'repo')));
    repo.file('README.md', '[Guide](nested/guide.md)');
    repo.file('nested/guide.md', '# Guide');
    repo.file('nested/guide.html', '<h1>Not the Markdown chapter</h1>');
    final snapshot = GitSnapshot.read(repo.directory.path, repo.commit());
    expect(
      () => chapterPaths(snapshot),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          allOf(contains('nested/guide.md'), contains('nested/guide.html')),
        ),
      ),
    );
  });

  test(
    'checks actual Markdown destinations, including references and raw HTML',
    () {
      for (final (text, link) in [
        ('[Guide][ref]\n\n[ref]: guide.md?q=1#target', 'guide.md?q=1#target'),
        (
          '<a href="/guide.md?q=1&amp;b=2#target">Guide</a>',
          '/guide.md?q=1&b=2#target',
        ),
        ('![Image](guide.md?q=1#target)', 'guide.md?q=1#target'),
      ]) {
        expect(
          () => rejectLossyLinks('book.md', text),
          throwsA(
            isA<StateError>().having(
              (error) => error.message,
              'message',
              allOf(contains('book.md'), contains(link)),
            ),
          ),
        );
      }
      expect(
        () => rejectLossyLinks('book.md', '''
`[Example](guide.md?q=1#target)`

```md
[Example](guide.md?q=1#target)
```

[External](https://example.invalid/guide.md?q=1#target)
[Fragment only](guide.md#target)
[Rendered page](guide.html?q=1#target)
'''),
        returnsNormally,
      );
    },
  );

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
      expect(
        temp.listSync().whereType<Directory>().map(
          (entry) => p.basename(entry.path),
        ),
        ['out'],
      );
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

  test('refuses a concurrent build of the same output', () async {
    final out = p.join(temp.path, 'out');
    final repo = p.join(temp.path, 'repo');
    final entered = Completer<void>();
    final finish = Completer<void>();
    final first = publishSite(
      out: out,
      repo: repo,
      build: (_, site) async {
        entered.complete();
        await finish.future;
        write(site, 'first', 'new site');
      },
    );
    await entered.future;
    var secondEntered = false;
    try {
      await expectLater(
        publishSite(
          out: out,
          repo: repo,
          build: (_, site) async {
            secondEntered = true;
            write(site, 'second', 'must not publish');
          },
        ),
        throwsA(
          isA<FileSystemException>().having(
            (error) => error.message,
            'message',
            contains('already building'),
          ),
        ),
      );
      expect(secondEntered, isFalse);
      expect(Directory(out).existsSync(), isFalse);
    } finally {
      finish.complete();
      await first;
    }
    expect(File(p.join(out, 'first')).readAsStringSync(), 'new site');
    expect(File(p.join(out, 'second')).existsSync(), isFalse);
    await publishSite(
      out: out,
      repo: repo,
      build: (_, site) async {
        write(site, 'third', 'next site');
      },
    );
    expect(File(p.join(out, 'third')).readAsStringSync(), 'next site');
  });

  test(
    'releases the publication lock while a child retains its descriptor',
    () async {
      final out = p.join(temp.path, 'out');
      final repo = p.join(temp.path, 'repo');
      final libc = DynamicLibrary.open('libc.so.6');
      final dup = libc.lookupFunction<Int Function(Int), int Function(int)>(
        'dup',
      );
      final close = libc.lookupFunction<Int Function(Int), int Function(int)>(
        'close',
      );
      Process? child;
      try {
        await publishSite(
          out: out,
          repo: repo,
          build: (_, site) async {
            final lock = temp.listSync().singleWhere(
              (entry) => entry.path.endsWith('.lock'),
            );
            final fd = Directory('/proc/self/fd')
                .listSync(followLinks: false)
                .whereType<Link>()
                .singleWhere((link) {
                  try {
                    return link.targetSync() == lock.path;
                  } on PathNotFoundException {
                    // The descriptor used to list /proc/self/fd has closed.
                    return false;
                  }
                });
            // dup clears CLOEXEC on the copy, so a stopped child can retain the
            // same open file description across exec, with no fork timing race.
            final inherited = dup(int.parse(p.basename(fd.path)));
            expect(inherited, isNonNegative);
            try {
              final process = await Process.start('sh', [
                '-c',
                r'kill -STOP "$$"',
              ]);
              child = process;
              expect(
                Link('/proc/${process.pid}/fd/$inherited').targetSync(),
                lock.path,
              );
            } finally {
              close(inherited);
            }
            write(site, 'first', 'published');
          },
        );
        await publishSite(
          out: out,
          repo: repo,
          build: (_, site) async => write(site, 'second', 'published'),
        );
        expect(File(p.join(out, 'second')).readAsStringSync(), 'published');
      } finally {
        if (child case final process?) {
          process.kill(ProcessSignal.sigkill);
          await process.exitCode;
        }
      }
    },
  );

  test('reports native rename failures without replacing the old site', () {
    final out = Directory(p.join(temp.path, 'out'))..createSync();
    write(out, siteMarker, 'owned');
    final witness = write(out, 'old', 'keep');
    final stage = Directory(p.join(temp.path, 'stage'))..createSync();
    write(stage, siteMarker, 'owned');
    final candidate = write(stage, 'new', 'not published');

    Matcher errno(int code) => isA<FileSystemException>()
        .having((error) => error.path, 'path', out.path)
        .having((error) => error.osError?.errorCode, 'errno', code);
    expect(
      () => renameSiteAtomically(stage.path, out.path, replaceExisting: false),
      throwsA(errno(17)), // EEXIST
    );
    expect(
      () => renameSiteAtomically(
        p.join(temp.path, 'missing'),
        out.path,
        replaceExisting: true,
      ),
      throwsA(errno(2)), // ENOENT
    );
    expect(witness.readAsStringSync(), 'keep');
    expect(candidate.readAsStringSync(), 'not published');
    expect(File(p.join(out.path, 'new')).existsSync(), isFalse);
  });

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

import 'dart:io';

import 'package:html/dom.dart';
import 'package:path/path.dart' as p;

import 'book_source.dart';
import 'database_catalog.dart';
import 'database_chapters.dart';
import 'flutter_catalog.dart';
import 'flutter_surfaces.dart';
import 'git_snapshot.dart';
import 'pinned_tools.dart';
import 'site_html.dart';
import 'site_output.dart';
import 'site_templates.dart';

final class BuildSummary {
  final String outDir;
  final String basePath;
  final String sha;
  final int markdownFiles;
  final int stagedImages;
  final int htmlPages;
  final int rewrittenGithubLinks;

  const BuildSummary({
    required this.outDir,
    required this.basePath,
    required this.sha,
    required this.markdownFiles,
    required this.stagedImages,
    required this.htmlPages,
    required this.rewrittenGithubLinks,
  });
}

Future<BuildSummary> buildDocsSite({
  required String repoRoot,
  required String outDir,
  String basePath = '/bullbitcoin-mobile/',
  String? sha,
  String? cacheDir,
  String? flutterBundleDir,
}) async {
  final repo = Directory(repoRoot).resolveSymbolicLinksSync();
  final out = p.canonicalize(outDir);
  final prefix = normalizeBasePath(basePath);
  final cache = cacheDir ?? defaultCacheDir();

  return publishSite(
    out: out,
    repo: repo,
    build: (work, site) async {
      final snapshot = GitSnapshot.read(repo, sha ?? 'HEAD');
      return withGitBlobs(repo, snapshot, (blobs) async {
        final databases = await DatabaseCatalog.read(snapshot, blobs);
        final chapters = ChapterCatalog.read(
          snapshot,
          renderDatabaseChapters(databases, snapshot.commit),
        );
        final book = Directory(p.join(work.path, 'book'))..createSync();
        final docs = p.join(site.path, 'docs');
        for (final name in [
          'bull.css',
          'nav.js',
          'NOTICE.txt',
          'bull-mermaid.js',
        ]) {
          await blobs.write(
            'tools/docs_site/assets/$name',
            p.join(site.path, 'assets', name),
          );
        }
        for (final name in ['BebasNeue-Regular.ttf', 'GolosText.ttf']) {
          await blobs.write(
            'assets/fonts/$name',
            p.join(site.path, 'assets', 'fonts', name),
          );
        }
        await stageBook(
          book: book,
          chapters: chapters,
          blobs: blobs,
          basePath: prefix,
        );
        final mdbook = await ensurePinnedAsset(
          PinnedTools.mdbook,
          cacheDir: cache,
        );
        final pagefind = await ensurePinnedAsset(
          PinnedTools.pagefind,
          cacheDir: cache,
        );
        final mermaid = await ensurePinnedAsset(
          PinnedTools.mermaid,
          cacheDir: cache,
        );
        _write(
          p.join(book.path, 'theme', 'css', 'bull-mdbook.css'),
          mdbookCustomCss,
        );
        final scripts = Directory(p.join(book.path, 'theme', 'js'))
          ..createSync(recursive: true);
        File(mermaid).copySync(p.join(scripts.path, 'mermaid.min.js'));
        File(p.join(site.path, 'assets', 'bull-mermaid.js'))
            .copySync(p.join(scripts.path, 'bull-mermaid.js'));
        // Inherited MDBOOK_* overrides could re-enable executable preprocessors
        // or change which files the renderer reads and writes.
        await _run(mdbook, [
          'build',
          book.path,
          '--dest-dir',
          docs,
        ], cleanMdbookEnvironment: true);

        _write(
          p.join(site.path, 'index.html'),
          buildHomeHtml(
            basePath: prefix,
            shortSha: snapshot.commit.substring(0, 10),
            commitDate: snapshot.commitDate,
            docPageCount: chapters.ordered.length,
            chapterPaths: chapters.paths,
            includeFlutter: flutterBundleDir != null,
          ),
        );
        _write(
          p.join(site.path, 'search', 'index.html'),
          buildSearchHtml(basePath: prefix),
        );

        final surfaces = flutterBundleDir == null
            ? null
            : await FlutterCatalog.read(blobs);
        if (surfaces != null && flutterBundleDir != null) {
          stageFlutterSurfaces(
            bundle: Directory(flutterBundleDir),
            site: site,
            catalog: surfaces,
            commit: snapshot.commit,
            prefix: prefix,
          );
        }
        final html = HtmlSite(site, prefix, surfaces: surfaces);
        final links = ChapterLinks(snapshot, chapters.paths, prefix);
        for (final (:source, :output, generated: _) in chapters.ordered) {
          final page = html.pages['docs/$output'];
          if (page == null) {
            throw StateError('mdBook did not render $source as $output');
          }
          links.rewrite(page, source, output);
          decorateBookPage(page, prefix);
        }
        final notFound = html.pages['docs/404.html'];
        if (notFound == null) {
          throw StateError('mdBook did not render 404.html');
        }
        decorateBookPage(notFound, prefix);
        notFound.body?.attributes['data-pagefind-ignore'] = 'all';
        // A fragment-only heading link would resolve against 404's <base>,
        // not the 404 document. The error heading does not need a permalink.
        for (final heading in notFound.querySelectorAll('main a.header')) {
          heading.attributes.remove('href');
        }
        for (final image in links.images) {
          final destination = p.join(docs, image);
          if (FileSystemEntity.typeSync(destination, followLinks: false) !=
              FileSystemEntityType.notFound) {
            throw StateError('Image conflicts with a generated asset: $image');
          }
          await blobs.write(image, destination);
        }
        if (surfaces != null) {
          for (final MapEntry(key: path, value: page) in html.pages.entries) {
            if (path == 'index.html' ||
                path == 'search/index.html' ||
                path.startsWith('docs/')) {
              page.head?.append(
                Element.tag('meta')
                  ..attributes['name'] = 'bull-flutter-surfaces'
                  ..attributes['content'] = 'available',
              );
            }
          }
        }

        html.checkBookNavigation(chapters.paths.values);
        html.check(
          alignHeadings: true,
          pendingResources: const {
            'pagefind/pagefind-ui.css',
            'pagefind/pagefind-ui.js',
          },
        );
        _requireValid([...links.missing, ...html.errors]);
        html.save();
        await _run(pagefind, [
          '--site',
          site.path,
          '--output-subdir',
          'pagefind',
        ]);
        final validated = HtmlSite(site, prefix, surfaces: surfaces)..check();
        _requireValid(validated.errors);

        return BuildSummary(
          outDir: out,
          basePath: prefix,
          sha: snapshot.commit,
          markdownFiles: chapters.ordered.length,
          stagedImages: links.images.length,
          htmlPages: validated.pages.length,
          rewrittenGithubLinks: links.githubLinks,
        );
      });
    },
  );
}

void _requireValid(List<String> errors) {
  if (errors.isNotEmpty) {
    throw StateError(
      'Site has ${errors.length} broken link(s):\n${errors.join('\n')}',
    );
  }
}

void _write(String path, String text) {
  final file = File(path);
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(text);
}

Future<void> _run(
  String executable,
  List<String> arguments, {
  bool cleanMdbookEnvironment = false,
}) async {
  final result = await Process.run(
    executable,
    arguments,
    includeParentEnvironment: !cleanMdbookEnvironment,
    environment: cleanMdbookEnvironment
        ? (Map.of(Platform.environment)
            ..removeWhere((key, _) => key.startsWith('MDBOOK_')))
        : null,
  );
  if (result.exitCode != 0) {
    throw StateError(
      '${p.basename(executable)} failed (${result.exitCode}):\n'
      '${result.stdout}\n${result.stderr}',
    );
  }
}

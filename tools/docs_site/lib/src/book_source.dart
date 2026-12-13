import 'dart:convert';
import 'dart:io';

import 'package:html/parser.dart' as html;
import 'package:markdown/markdown.dart' as markdown;
import 'package:path/path.dart' as p;

import 'git_snapshot.dart';

// Match mdBook's scheme exemption, which does not exempt //authority URLs.
final _mdbookScheme = RegExp(r'^[a-z][a-z0-9+.-]*:');

const bookConfiguration = '''
[book]
title = "BULL — Docs"
src = "src"

[build]
create-missing = false
use-default-preprocessors = false

[output.html]
additional-css = ["theme/css/bull-mdbook.css"]
additional-js = ["theme/js/mermaid.min.js", "theme/js/bull-mermaid.js"]
default-theme = "coal"
preferred-dark-theme = "coal"

[output.html.search]
enable = false

[output.html.print]
enable = false
''';

String encodePath(String path) =>
    path.split('/').map(Uri.encodeComponent).join('/');

/// Deliberately give the first chapter the root index path. This avoids
/// publishing and indexing both mdBook's README.html and its index alias.
Map<String, String> chapterPaths(GitSnapshot snapshot) {
  if (!snapshot.blobs.containsKey('README.md')) {
    throw StateError('The selected commit has no regular README.md');
  }
  final paths =
      snapshot.blobs.keys
          .where(
            (path) =>
                path.endsWith('.md') &&
                path != 'README.md' &&
                path != 'SUMMARY.md',
          )
          .toList()
        ..sort();
  final chapters = {
    'README.md': 'index.html',
    for (final path in paths) path: p.posix.setExtension(path, '.html'),
  };
  if (chapters.values.toSet().length != chapters.length ||
      chapters.values.any(
        const {'404.html', 'toc.html', 'print.html'}.contains,
      )) {
    throw StateError('A chapter conflicts with a reserved mdBook output path');
  }
  for (final MapEntry(key: source, value: output) in chapters.entries) {
    // mdBook also rewrites links to README.md as README.html, although we
    // stage and publish that chapter as index.html.
    for (final alias in {output, p.posix.setExtension(source, '.html')}) {
      if (snapshot.blobs.containsKey(alias)) {
        throw StateError(
          'Ambiguous chapter link: $source and $alias are both committed',
        );
      }
    }
  }
  return chapters;
}

Future<void> stageBook({
  required Directory book,
  required Map<String, String> chapters,
  required GitBlobs blobs,
  required String basePath,
}) async {
  final summary = StringBuffer('# Summary\n\n[Home](index.md)\n');
  String? section;
  for (final MapEntry(key: source, value: output) in chapters.entries) {
    final staged = p.posix.setExtension(output, '.md');
    final file = p.join(book.path, 'src', staged);
    await blobs.write(source, file);
    final text = File(file).readAsStringSync();
    rejectLossyLinks(source, text);
    if (source == 'README.md') continue;
    final top = source.contains('/') ? source.split('/').first : 'Root guides';
    if (section != top) {
      summary.writeln('\n# ${_escapeLabel(top)}\n');
      section = top;
    }
    final title = const LineSplitter()
        .convert(text)
        .where((line) => line.startsWith('# '))
        .firstOrNull
        ?.substring(2)
        .trim();
    summary.writeln(
      '- [${_escapeLabel(title == null || title.isEmpty ? source : title)}]'
      '(${encodePath(staged)})',
    );
  }
  File(p.join(book.path, 'src', 'SUMMARY.md'))
      .writeAsStringSync(summary.toString());
  File(p.join(book.path, 'book.toml')).writeAsStringSync(
    bookConfiguration.replaceFirst(
      '[output.html]\n',
      '[output.html]\nsite-url = "${basePath}docs/"\n',
    ),
  );
}

/// mdBook 0.5.4's HTML renderer drops everything after `.md` unless the
/// following character is `#`. Inspect only the source destinations; this
/// auxiliary HTML is never staged or published.
void rejectLossyLinks(String source, String text) {
  final fragment = html.parseFragment(
    markdown.markdownToHtml(
      text,
      extensionSet: markdown.ExtensionSet.gitHubFlavored,
    ),
  );
  for (final element in fragment.querySelectorAll('a[href], img[src]')) {
    final name = element.localName == 'a' ? 'href' : 'src';
    final link = element.attributes[name]?.trim();
    if (link == null) continue;
    final uri = Uri.tryParse(link);
    if (uri != null &&
        !_mdbookScheme.hasMatch(link) &&
        uri.hasQuery &&
        uri.path.endsWith('.md')) {
      throw StateError(
        '$source: mdBook would truncate the destination "$link". '
        'Use a rendered .html destination for a query on a chapter link.',
      );
    }
  }
}

String _escapeLabel(String label) => label.replaceAllMapped(
  RegExp(r'''[\\`*_{}\[\]<>()#!&|]'''),
  (m) => '\\${m[0]}',
);

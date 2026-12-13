import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'git_snapshot.dart';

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
    if (source == 'README.md') continue;
    final top = source.contains('/') ? source.split('/').first : 'Root guides';
    if (section != top) {
      summary.writeln('\n# ${_escapeLabel(top)}\n');
      section = top;
    }
    final title = const LineSplitter()
        .convert(File(file).readAsStringSync())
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

String _escapeLabel(String label) => label.replaceAllMapped(
  RegExp(r'''[\\`*_{}\[\]<>()#!&|]'''),
  (m) => '\\${m[0]}',
);

import 'dart:io';

const _policyDocs = ['AGENTS.md', 'ARCHITECTURE.md', 'CONTRIBUTING.md'];
const referenceDocs = [
  ..._policyDocs,
  'tools/README.md',
  'packages/bull_ui/README.md',
  'packages/atlas/README.md',
  'packages/secrets/README.md',
];

void main() {
  final issues = checkDocReferences(Directory.current);
  for (final issue in issues) {
    stderr.writeln(issue);
  }
  if (issues.isNotEmpty) exitCode = 1;
}

// Handle the repository's inline links, including angle-bracket destinations,
// one level of balanced parentheses, escaped punctuation and optional titles.
final _links = RegExp(
  r'''(?<!\\)\[((?:\\.|[^\[\]\n])*)\]\([ \t]*'''
  r'''(?:<([^<>\n]*)>|((?:\\.|[^\s()<>\\]|\([^()\n]*\))*))'''
  r'''(?:[ \t]+(?:"[^"\n]*"|'[^'\n]*'|\([^)\n]*\)))?[ \t]*\)''',
);
final _inlineCode = RegExp(r'(?<![\\`])(`+)(?!`)([\s\S]*?)(?<!`)\1(?!`)');
final _fence = RegExp(r'^ {0,3}(`{3,}|~{3,})(.*)$');
final _atx = RegExp(r'^ {0,3}#{1,6}[ \t]+(.*)$');
final _setext = RegExp(r'^ {0,3}(?:=+|-+)[ \t]*$');
final _externalUrl = RegExp(r'^(?:https?:|mailto:|//)', caseSensitive: false);
final _lineAnchor = RegExp(r'^L\d+(?:-L?\d+)?$');
final _markdownEscape = RegExp(r'\\([!-\/:-@\[-`{-~])');

// Segregate fenced code before looking for inline spans so an unmatched
// backtick in a code sample cannot swallow subsequent prose.
Iterable<({String? language, String text})> _blocks(String markdown) sync* {
  var buffer = StringBuffer();
  String? opener;
  String? language;
  for (final line in markdown.split('\n')) {
    final fence = _fence.firstMatch(line);
    final marker = fence?.group(1);
    final info = fence?.group(2)?.trim() ?? '';
    if (opener == null) {
      if (marker != null && (marker.startsWith('~') || !info.contains('`'))) {
        yield (language: null, text: buffer.toString());
        buffer = StringBuffer();
        opener = marker;
        language = info.split(RegExp(r'\s+')).first;
      } else {
        buffer.writeln(line);
      }
    } else if (marker != null && marker.startsWith(opener) && info.isEmpty) {
      yield (language: language, text: buffer.toString());
      buffer = StringBuffer();
      opener = null;
      language = null;
    } else {
      buffer.writeln(line);
    }
  }
  yield (language: language, text: buffer.toString());
}

Set<String> _headingAnchors(String markdown) {
  final seen = <String>{};
  final suffixes = <String, int>{};
  for (final block in _blocks(markdown).where((b) => b.language == null)) {
    String? previousLine;
    for (final line in block.text.split('\n')) {
      final heading = _atx.firstMatch(line)?.group(1);
      final text = heading != null
          ? heading.replaceFirst(RegExp(r'[ \t]+#+[ \t]*$'), '')
          : _setext.hasMatch(line)
          ? previousLine
          : null;
      if (text == null) {
        previousLine = line.trim().isEmpty ? null : line;
        continue;
      }
      previousLine = null;
      // GitHub uses the heading's rendered text, removes punctuation and
      // emoji, and replaces each ASCII space with one hyphen (no collapsing).
      final slug = text
          .trim()
          .replaceAllMapped(_inlineCode, (match) => match.group(2) ?? '')
          .replaceAllMapped(_links, (match) => match.group(1) ?? '')
          .replaceAll(RegExp(r'<[^>]+>'), '')
          .replaceAll(RegExp(r'[\uFE0E\uFE0F\u20E3]'), '')
          .toLowerCase()
          .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}_ -]', unicode: true), '')
          .replaceAll(' ', '-');
      var anchor = slug;
      var suffix = suffixes[slug] ?? 0;
      while (!seen.add(anchor)) {
        suffix += 1;
        anchor = '$slug-$suffix';
      }
      suffixes[slug] = suffix;
    }
  }
  return seen;
}

final _makeRule = RegExp(r'^([\w.-]+(?: +[\w.-]+)*) *:(?!=)', multiLine: true);
final _makeCommand = RegExp(r'(?<![\w./-])make[ \t]+([^;&|#\n]+)');
final _shellWord = RegExp(r'''(?:<[^<>\n]*>|"[^"]*"|'[^']*'|[^\s<>"'])+''');
final _target = RegExp(r'^[\w.-]+$');
const _optionsWithValue = {
  '-C',
  '--directory',
  '-f',
  '--file',
  '--makefile',
  '-I',
  '--include-dir',
  '-o',
  '--old-file',
  '--assume-old',
  '-W',
  '--what-if',
  '--new-file',
  '--assume-new',
};

Iterable<String> _makeTargets(String shell) sync* {
  final commands = shell
      .replaceAll(RegExp(r'\\\r?\n'), ' ')
      .replaceAll(RegExp(r'^[ \t]*#[^\n]*', multiLine: true), '');
  for (final command in _makeCommand.allMatches(commands)) {
    final args = command.group(1) ?? '';
    var skipOptionValue = false;
    for (final match in _shellWord.allMatches(args)) {
      final word = match.group(0) ?? '';
      if (skipOptionValue) {
        skipOptionValue = false;
      } else if (_optionsWithValue.contains(word)) {
        skipOptionValue = true;
      } else if (!word.startsWith('-') && _target.hasMatch(word)) {
        // `release`, `debug` and `beta` are ordinary grouped make goals in
        // this repository, so check them just like `android`.
        yield word;
      }
    }
  }
}

List<String> checkDocReferences(
  Directory root, {
  List<String> documents = referenceDocs,
  List<String> makeDocuments = _policyDocs,
}) {
  final issues = <String>[];
  final contents = <Uri, String>{};
  final anchors = <Uri, Set<String>>{};
  final makefile = File.fromUri(root.absolute.uri.resolve('makefile'));
  final makeTargets = {
    for (final match in _makeRule.allMatches(makefile.readAsStringSync()))
      ...(match.group(1) ?? '').split(RegExp(r' +')),
  };
  for (final document in documents) {
    final source = root.absolute.uri.resolve(document);
    final file = File.fromUri(source);
    if (!file.existsSync()) {
      issues.add('$document: missing checked document');
      continue;
    }
    final shellCode = <String>[];
    final markdown = contents.putIfAbsent(source, file.readAsStringSync);
    for (final block in _blocks(markdown)) {
      if (block.language != null) {
        if (block.language == 'sh' || block.language == 'bash') {
          shellCode.add(block.text);
        }
        continue;
      }
      final prose = block.text.replaceAllMapped(_inlineCode, (match) {
        shellCode.add(match.group(2) ?? '');
        // Keep the link label in [`a code label`](path), but never match a
        // Markdown link example inside the code span itself.
        return ' ';
      });
      for (final match in _links.allMatches(prose)) {
        final raw = (match.group(2) ?? match.group(3) ?? '').replaceAllMapped(
          _markdownEscape,
          (escape) => escape.group(1) ?? '',
        );
        if (raw.isEmpty || _externalUrl.hasMatch(raw)) continue;
        final resolved = source.resolve(raw);
        final target = resolved.removeFragment().replace(query: '');
        if (FileSystemEntity.typeSync(target.toFilePath()) ==
            FileSystemEntityType.notFound) {
          issues.add('$document: missing link target $raw');
          continue;
        }
        final fragment = Uri.decodeComponent(resolved.fragment);
        if (fragment.isEmpty ||
            _lineAnchor.hasMatch(fragment) ||
            !target.path.toLowerCase().endsWith('.md')) {
          continue;
        }
        final known = anchors.putIfAbsent(target, () {
          final markdown = contents.putIfAbsent(
            target,
            File.fromUri(target).readAsStringSync,
          );
          return _headingAnchors(markdown);
        });
        if (!known.contains(fragment)) {
          issues.add('$document: missing Markdown anchor $raw');
        }
      }
    }
    if (!makeDocuments.contains(document)) continue;
    for (final target in shellCode.expand(_makeTargets).toSet()) {
      if (!makeTargets.contains(target)) {
        issues.add('$document: unknown make target $target');
      }
    }
  }
  return issues;
}

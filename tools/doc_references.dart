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
final _externalUrl = RegExp(r'^(?:https?:|mailto:)', caseSensitive: false);
final _lineAnchor = RegExp(r'^L\d+(?:-L?\d+)?$');
final _markdownEscape = RegExp(r'\\([!-\/:-@\[-`{-~])');
final _badPercentEscape = RegExp(r'%(?![0-9a-fA-F]{2})');
final _htmlTag = RegExp(r'</?[a-zA-Z][^>]*>');
final _headingMarkup = RegExp(
  '${_inlineCode.pattern}|${_links.pattern}|${_htmlTag.pattern}',
);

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

// Code is emitted verbatim, link labels are rendered recursively, and raw
// HTML tags contribute nothing. The two code groups precede the link label.
String _renderedHeading(String text) => text.replaceAllMapped(
  _headingMarkup,
  (match) => match.group(2) ?? _renderedHeading(match.group(3) ?? ''),
);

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
      final slug = _renderedHeading(text)
          .trim()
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

// Directory URIs end with a slash, so this comparison also rejects siblings
// whose names happen to share the repository directory's prefix.
bool _withinRoot(Uri root, Uri target) =>
    target.path.startsWith(root.path) ||
    target.path == root.path.substring(0, root.path.length - 1);

({File file, String fragment})? _resolveReference(Uri source, String raw) {
  try {
    if (_badPercentEscape.hasMatch(raw) || Uri.tryParse(raw) == null) {
      return null;
    }
    final resolved = source.resolve(raw);
    if (resolved.scheme != 'file' || resolved.host.isNotEmpty) return null;
    return (
      file: File.fromUri(resolved.removeFragment().replace(query: '')),
      fragment: Uri.decodeComponent(resolved.fragment),
    );
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  } on UnsupportedError {
    return null;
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
  final lexicalRoot = root.absolute.uri.normalizePath();
  final canonicalRoot = Directory(root.resolveSymbolicLinksSync()).uri;
  final makefile = File.fromUri(lexicalRoot.resolve('makefile'));
  final makeTargets = {
    for (final match in _makeRule.allMatches(makefile.readAsStringSync()))
      ...(match.group(1) ?? '').split(RegExp(r' +')),
  };
  for (final document in documents) {
    if (document.startsWith('/')) {
      issues.add('$document: checked document escapes repository root');
      continue;
    }
    final reference = _resolveReference(lexicalRoot, document);
    if (reference == null) {
      issues.add('$document: malformed checked document');
      continue;
    }
    final file = reference.file;
    final source = file.uri.normalizePath();
    if (!_withinRoot(lexicalRoot, source)) {
      issues.add('$document: checked document escapes repository root');
      continue;
    }
    if (!file.existsSync()) {
      issues.add('$document: missing checked document');
      continue;
    }
    if (!_withinRoot(
      canonicalRoot,
      File(file.resolveSymbolicLinksSync()).uri,
    )) {
      issues.add('$document: checked document escapes repository root');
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
        if (raw.startsWith('/')) {
          issues.add('$document: link escapes repository root $raw');
          continue;
        }
        final reference = _resolveReference(source, raw);
        if (reference == null) {
          issues.add('$document: malformed link target $raw');
          continue;
        }
        final (:file, :fragment) = reference;
        final target = file.uri.normalizePath();
        if (!_withinRoot(lexicalRoot, target)) {
          issues.add('$document: link escapes repository root $raw');
          continue;
        }
        if (FileSystemEntity.typeSync(file.path) ==
            FileSystemEntityType.notFound) {
          issues.add('$document: missing link target $raw');
          continue;
        }
        if (!_withinRoot(
          canonicalRoot,
          File(file.resolveSymbolicLinksSync()).uri,
        )) {
          issues.add('$document: link escapes repository root $raw');
          continue;
        }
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

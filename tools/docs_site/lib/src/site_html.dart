import 'dart:io';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;
import 'package:path/path.dart' as p;

import 'book_source.dart';
import 'flutter_catalog.dart';
import 'git_snapshot.dart';
import 'site_templates.dart';

const _images = {'.png', '.jpg', '.jpeg', '.gif', '.svg', '.webp'};

String normalizeBasePath(String raw) {
  final inner = raw
      .trim()
      .replaceFirst(RegExp(r'^/'), '')
      .replaceFirst(RegExp(r'/$'), '');
  if (inner.isEmpty && raw.trim() != '//') return '/';
  if (inner
      .split('/')
      .any(
        (part) =>
            part == '.' ||
            part == '..' ||
            !RegExp(r'^[A-Za-z0-9._~-]+$').hasMatch(part),
      )) {
    throw FormatException('Invalid site base path: $raw');
  }
  return '/$inner/';
}

typedef ResourceLink = ({Element element, String attribute, Uri uri});

Iterable<ResourceLink> _links(Iterable<Element> elements) sync* {
  for (final element in elements) {
    if (element.localName == 'base') continue;
    for (final attribute in ['href', 'src']) {
      final raw = element.attributes[attribute]?.trim();
      if (raw == null || raw.isEmpty) continue;
      final uri = Uri.parse(raw);
      if (!uri.hasScheme && !uri.hasAuthority) {
        yield (element: element, attribute: attribute, uri: uri);
      }
    }
  }
}

/// URLs must not decode into another path boundary.
String _decodedPath(Uri url) {
  final segments = url.pathSegments;
  if (segments.any(
    (s) => s.contains('/') || s.contains('\\') || s.contains('\x00'),
  )) {
    throw FormatException('Unsupported path segment: $url');
  }
  return '${url.path.startsWith('/') ? '/' : ''}${segments.join('/')}';
}

String _withPath(String path, Uri original) =>
    '$path${original.hasQuery ? '?${original.query}' : ''}'
    '${original.hasFragment ? '#${original.fragment}' : ''}';

/// Rewrites only chapter content; mdBook's navigation and resources already
/// use paths relative to the rendered document, not paths in the repository.
final class ChapterLinks {
  final GitSnapshot snapshot;
  final Map<String, String> chapters;
  final String basePath;
  final Set<String> images = {};
  final List<String> missing = [];
  int githubLinks = 0;

  ChapterLinks(this.snapshot, this.chapters, this.basePath);

  void rewrite(Document page, String source, String output) {
    final main = page.querySelector('main');
    if (main == null) throw StateError('Missing mdBook chapter body: $output');
    main.attributes['data-pagefind-body'] = '';
    main.attributes['data-pagefind-filter'] = 'section:Documentation';
    for (final code in main.querySelectorAll('code.language-mermaid')) {
      code.classes
        ..remove('language-mermaid')
        ..addAll(['nohighlight', 'bull-mermaid-code']);
    }
    for (final (:element, :attribute, :uri) in _links(
      main.querySelectorAll('a[href], img[src]'),
    )) {
      if (uri.path.isEmpty) continue;
      final decoded = _decodedPath(uri);
      final path = p.posix.normalize(
        decoded.startsWith('/')
            ? decoded.substring(1)
            : p.posix.join(p.posix.dirname(source), decoded),
      );
      // The HTML backend changes .md suffixes even with preprocessors off.
      final markdown = p.posix.setExtension(path, '.md');
      final repoPath =
          path.endsWith('.html') &&
              !snapshot.blobs.containsKey(path) &&
              (chapters.containsKey(markdown) ||
                  snapshot.blobs.containsKey(markdown))
          ? markdown
          : path;
      final chapter = chapters[repoPath];
      final isImage = element.localName == 'img';
      final isFile = snapshot.blobs.containsKey(repoPath);
      if (!isImage && chapter != null) {
        element.attributes[attribute] = _local(chapter, output, uri);
      } else if (isImage &&
          isFile &&
          _images.contains(p.posix.extension(path).toLowerCase())) {
        images.add(path);
        element.attributes[attribute] = _local(path, output, uri);
      } else if (isFile || snapshot.directories.contains(path)) {
        final kind = isFile ? 'blob' : 'tree';
        final href = _withPath(
          githubSourceUrl(snapshot.commit, repoPath, kind: kind),
          uri,
        );
        if (isImage) {
          element.replaceWith(
            Element.tag('a')
              ..attributes['href'] = href
              ..text = element.attributes['alt']?.trim().isNotEmpty == true
                  ? element.attributes['alt'] ?? path
                  : path,
          );
        } else {
          element.attributes[attribute] = href;
        }
        githubLinks++;
      } else {
        missing.add(
          '$source: $uri (not present in ${snapshot.commit.substring(0, 10)})',
        );
      }
    }
  }

  String _local(String path, String output, Uri original) {
    final url = original.path.startsWith('/')
        ? '${basePath}docs/${encodePath(path)}'
        : encodePath(p.posix.relative(path, from: p.posix.dirname(output)));
    return _withPath(url, original);
  }
}

void decorateBookPage(Document page, String basePath) {
  page.head?.nodes.addAll(
    html
        .parseFragment(
          '<meta name="bull-base-path" content="$basePath">'
          '$earlyThemeInitScript'
          '<link rel="stylesheet" href="${basePath}assets/bull.css">',
          container: 'head',
        )
        .nodes,
  );
  page.body?.nodes.addAll(
    html
        .parseFragment('<script src="${basePath}assets/nav.js"></script>')
        .nodes,
  );
}

/// Resolves resources using browser URL semantics (including 404.html's base)
/// and checks real DOM IDs. External links are intentionally not fetched.
final class HtmlSite {
  final Directory root;
  final String prefix;
  final Map<String, Document> pages = {};
  final List<String> errors = [];
  static final _origin = Uri.parse('https://docs.invalid');
  final Set<String> atlasIds;
  final Set<String> widgetbookPaths;

  HtmlSite(this.root, this.prefix, {FlutterCatalog? surfaces})
    : atlasIds = surfaces?.atlasIds ?? const {},
      widgetbookPaths = surfaces?.widgetbookPaths ?? const {} {
    for (final file
        in root
            .listSync(recursive: true, followLinks: false)
            .whereType<File>()) {
      if (file.path.endsWith('.html')) {
        pages[p.relative(file.path, from: root.path)] = html.parse(
          file.readAsStringSync(),
        );
      }
    }
  }

  Uri _pageUri(String path) => _origin.resolve('$prefix${encodePath(path)}');

  void check({
    bool alignHeadings = false,
    Set<String> pendingResources = const {},
  }) {
    final ids = {
      for (final MapEntry(:key, :value) in pages.entries)
        key: value
            .querySelectorAll('[id]')
            .map((element) => element.id)
            .toSet(),
    };
    for (final MapEntry(key: path, value: page) in pages.entries) {
      final pageUri = _pageUri(path);
      final base = page.querySelector('base[href]')?.attributes['href'];
      final baseUri = base == null ? pageUri : pageUri.resolve(base);
      for (final (:element, :attribute, :uri) in _links(
        page.querySelectorAll('[href], [src]'),
      )) {
        final resolved = baseUri.resolveUri(uri);
        final target = _checkTarget(path, uri, resolved, pendingResources);
        if (target != null &&
            element.localName == 'a' &&
            (resolved.hasQuery || resolved.hasFragment)) {
          final valid = _checkSurfaceRoute(target, resolved);
          if (valid != null) {
            if (!valid) {
              errors.add('$path: $uri (unknown or invalid Flutter route)');
            }
            continue;
          }
        }
        if (target == null ||
            !resolved.hasFragment ||
            resolved.fragment.isEmpty) {
          continue;
        }
        final anchors = ids[target];
        if (anchors == null) continue; // For example, an SVG image fragment.
        final fragment = Uri.decodeComponent(resolved.fragment);
        if (anchors.contains(fragment)) continue;
        if (alignHeadings && element.localName == 'a') {
          final matches = pages[target]
              ?.querySelectorAll(
                'h1[id], h2[id], h3[id], h4[id], h5[id], h6[id]',
              )
              .where(
                (heading) => _headingKey(heading.id) == _headingKey(fragment),
              );
          if (matches != null && matches.length == 1) {
            element.attributes[attribute] =
                '${uri.toString().split('#').first}#${Uri.encodeComponent(matches.single.id)}';
            continue;
          }
        }
        errors.add('$path: $uri (no ID "$fragment" in $target)');
      }
    }
  }

  bool? _checkSurfaceRoute(String target, Uri url) {
    bool singleParameter(Uri uri, String key, Set<String> allowed) {
      final queries = uri.queryParametersAll;
      final values = queries[key];
      return queries.length == 1 &&
          values != null &&
          values.length == 1 &&
          allowed.contains(values.single);
    }

    if (target == 'atlas/index.html' && atlasIds.isNotEmpty && url.hasQuery) {
      return !url.hasFragment && singleParameter(url, 'entry', atlasIds);
    }
    if (target == 'catalogue/index.html' &&
        widgetbookPaths.isNotEmpty &&
        url.fragment.startsWith('/')) {
      final fragment = Uri.tryParse(url.fragment);
      return !url.hasQuery &&
          fragment != null &&
          !fragment.hasScheme &&
          !fragment.hasAuthority &&
          fragment.path == '/' &&
          !fragment.hasFragment &&
          singleParameter(fragment, 'path', widgetbookPaths);
    }
    return null;
  }

  String? _checkTarget(
    String from,
    Uri original,
    Uri url,
    Set<String> pendingResources,
  ) {
    if (url.origin != _origin.origin || !url.path.startsWith(prefix)) {
      errors.add('$from: $original (outside site prefix $prefix)');
      return null;
    }
    var target = _decodedPath(url)
        .substring(Uri.decodeComponent(prefix).length);
    if (target.isEmpty || target.endsWith('/')) target += 'index.html';
    final absolute = p.join(root.path, target);
    if (!p.isWithin(root.path, absolute) ||
        (!pendingResources.contains(target) &&
            FileSystemEntity.typeSync(absolute, followLinks: false) !=
                FileSystemEntityType.file)) {
      errors.add('$from: $original (missing $target)');
      return null;
    }
    return target;
  }

  /// mdBook embeds a second copy of the sidebar in a script; its links are
  /// resolved with `path_to_root`, while the iframe links use toc.html's URL.
  void checkBookNavigation(Iterable<String> chapters) {
    final tocPath = 'docs/toc.html';
    final frame = pages[tocPath]?.querySelectorAll('a[href]');
    final scripts = Directory(p.join(root.path, 'docs'))
        .listSync()
        .whereType<File>()
        .where(
          (file) => RegExp(r'^toc-.*\.js$').hasMatch(p.basename(file.path)),
        );
    final script = scripts.length == 1 ? scripts.single.readAsStringSync() : '';
    final markup = RegExp(r"this\.innerHTML = '((?:\\.|[^'\\])*)';")
        .firstMatch(script)
        ?.group(1);
    if (frame == null ||
        markup == null ||
        !script.contains('link.href = path_to_root + href;')) {
      errors.add('Unrecognized mdBook sidebar output');
      return;
    }
    final dynamicLinks = html
        .parseFragment(
          markup.replaceAllMapped(
            RegExp(r'''\\(['\\])'''),
            (match) => match[1] ?? '',
          ),
        )
        .querySelectorAll('a[href]');
    final expected = chapters.map(encodePath).toList();
    final iframeUrls = frame.map(_normalizedHref).toList();
    final scriptUrls = dynamicLinks.map(_normalizedHref).toList();
    if (!_same(expected, iframeUrls) || !_same(expected, scriptUrls)) {
      errors.add('mdBook sidebar links do not match the chapter inventory');
    }
    for (final chapter in chapters) {
      final pagePath = 'docs/$chapter';
      final depth = '/'.allMatches(chapter).length;
      final expectedRoot = '../' * depth;
      final root = pages[pagePath]
          ?.querySelectorAll('script:not([src])')
          .map(
            (script) =>
                RegExp(r'const path_to_root = "([^"]*)";')
                    .firstMatch(script.text)
                    ?.group(1),
          )
          .whereType<String>()
          .firstOrNull;
      if (root != expectedRoot) {
        errors.add('$pagePath: incorrect path_to_root "$root"');
      }
    }
  }

  void save() {
    for (final MapEntry(key: path, value: page) in pages.entries) {
      File(p.join(root.path, path)).writeAsStringSync(page.outerHtml);
    }
  }
}

bool _same(List<String> expected, List<String?> actual) =>
    expected.length == actual.length &&
    Iterable<int>.generate(expected.length)
        .every((i) => expected[i] == actual[i]);

String? _normalizedHref(Element link) {
  final href = link.attributes['href'];
  return href == null ? null : Uri.parse(href).toString();
}

String _headingKey(String value) => value
    .toLowerCase()
    .replaceAll(RegExp(r'-+'), '-')
    .replaceAll(RegExp(r'^-|-$'), '');

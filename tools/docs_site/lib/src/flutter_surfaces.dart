import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:html/parser.dart' as html;
import 'package:path/path.dart' as p;

import 'flutter_catalog.dart';

const surfacePaths = {'atlas': 'Atlas', 'catalogue': 'Catalogue'};
const _escape = HtmlEscape();

/// Stages both bundles as one unit. The artifact identifies the selected Git
/// commit, and each Flutter shell must agree with the publication URL.
void stageFlutterSurfaces({
  required Directory bundle,
  required Directory site,
  required FlutterCatalog catalog,
  required String commit,
  required String prefix,
}) {
  final revision = File(p.join(bundle.path, 'sha.txt'));
  if (FileSystemEntity.typeSync(revision.path, followLinks: false) !=
          FileSystemEntityType.file ||
      revision.readAsStringSync().trim() != commit) {
    throw StateError('Flutter bundle SHA does not match $commit');
  }
  for (final MapEntry(key: surface, value: title) in surfacePaths.entries) {
    final input = Directory(p.join(bundle.path, surface));
    final versionPath = '$prefix$surface/$commit/';
    final destination = Directory(p.join(site.path, surface, commit));
    if (FileSystemEntity.typeSync(input.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw StateError('Missing Flutter bundle for $surface');
    }
    for (final entry in input.listSync(recursive: true, followLinks: false)) {
      final relative = p.relative(entry.path, from: input.path);
      if (entry is Directory) continue;
      if (entry is! File) {
        throw StateError('Unsupported entry in Flutter bundle: ${entry.path}');
      }
      final output = File(p.join(destination.path, relative));
      output.parent.createSync(recursive: true);
      entry.copySync(output.path);
    }
    for (final required in [
      'index.html',
      'flutter_bootstrap.js',
      'main.dart.js',
    ]) {
      if (!File(p.join(destination.path, required)).existsSync()) {
        throw StateError('Missing $required in Flutter bundle for $surface');
      }
    }
    final index = File(p.join(destination.path, 'index.html'));
    final shell = html.parse(index.readAsStringSync());
    if (shell.querySelector('base[href]')?.attributes['href'] != versionPath) {
      throw StateError(
        'Wrong Flutter base href for $surface; expected $versionPath',
      );
    }
    shell.body?.attributes['data-pagefind-ignore'] = 'all';
    index.writeAsStringSync(shell.outerHtml);
    _write(site, '$surface/release.json', jsonEncode({'sha': commit}));
    _write(site, '$surface/index.html', _launchShell(title, prefix));
  }
  for (final entry in catalog.atlas) {
    _write(
      site,
      'explore/atlas/${entry.id}.html',
      _card(
        prefix: prefix,
        title: entry.title,
        section: 'Atlas',
        details: [
          'Atlas flow: ${entry.flow}',
          'Frame status: ${entry.status}',
          if (entry.walletPath case final path?) 'Wallet route: $path',
        ],
        target: '${prefix}atlas/?entry=${Uri.encodeQueryComponent(entry.id)}',
        action: 'Open in Atlas',
      ),
    );
  }
  for (final item in catalog.cases) {
    final title = item.names.join(' / ');
    final id = sha256.convert(utf8.encode(item.path));
    _write(
      site,
      'explore/catalogue/$id.html',
      _card(
        prefix: prefix,
        title: title,
        section: 'Catalogue',
        details: [
          'Widgetbook use case: ${item.names.last}',
          'Catalogue path: ${item.path}',
        ],
        target:
            '${prefix}catalogue/#/?path=${Uri.encodeQueryComponent(item.path)}',
        action: 'Open in Catalogue',
      ),
    );
  }
}

// This document stays byte-for-byte stable between deployments. A no-store
// fetch selects one revision before Flutter sees the base URL; no history
// rewrite is necessary, so Widgetbook sees the original hash route.
String _launchShell(String title, String prefix) =>
    '''
<!doctype html>
<html lang="en">
<head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>BULL $title</title><link rel="stylesheet" href="${prefix}assets/bull.css"></head>
<body class="bull-flutter-shell" data-pagefind-ignore="all">
<header class="bull-flutter-header">
  <a class="bt-brand" href="$prefix" aria-label="BULL developer documentation"><span class="bt-brand-dot" aria-hidden="true"></span>BULL</a>
  <span>$title</span>
</header>
<div id="bull-flutter-host"><p id="launch-status" role="status">Loading $title…</p></div>
<script>
(async () => {
  const tabTitle = 'BULL $title';
  // Widgetbook supplies its own title; keep the public shell title instead.
  new MutationObserver(() => {
    if (document.title !== tabTitle) document.title = tabTitle;
  }).observe(document.querySelector('title'), {subtree: true, childList: true, characterData: true});
  const status = document.getElementById('launch-status');
  const failed = () => { status.textContent = 'Could not load $title. Reload to try again.'; };
  const timeout = setTimeout(failed, 30000);
  window.addEventListener('error', failed, true);
  window.addEventListener('unhandledrejection', failed);
  window.addEventListener('flutter-first-frame', () => {
    clearTimeout(timeout);
    window.removeEventListener('error', failed, true);
    window.removeEventListener('unhandledrejection', failed);
    status.remove();
  }, {once: true});
  try {
    const response = await fetch('release.json', {cache: 'no-store'});
    if (!response.ok) throw new Error('Release not available');
    const {sha} = await response.json();
    if (typeof sha !== 'string' || !/^[a-f0-9]{40,64}\$/.test(sha)) throw new Error('Invalid release');
    const base = document.createElement('base');
    base.href = new URL(sha + '/', location.href).href;
    document.head.append(base);
    const script = document.createElement('script');
    script.src = 'flutter_bootstrap.js';
    document.body.append(script);
  } catch (_) {
    failed();
  }
})();
</script>
</body>
</html>
''';

String _card({
  required String prefix,
  required String title,
  required String section,
  required List<String> details,
  required String target,
  required String action,
}) =>
    '''
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="bull-base-path" content="$prefix"><meta name="bull-flutter-surfaces" content="available">
<title>${_escape.convert(title)} — BULL $section</title>
<link rel="stylesheet" href="${prefix}assets/bull.css">
</head>
<body>
<main class="docs-discovery" data-pagefind-body data-pagefind-filter="section:$section">
<h1>${_escape.convert(title)}</h1>
${details.map((detail) => '<p>${_escape.convert(detail)}</p>').join('\n')}
<p><a href="${_escape.convert(target)}">$action</a></p>
</main>
<script src="${prefix}assets/nav.js"></script>
</body>
</html>
''';

void _write(Directory root, String relative, String text) {
  final file = File(p.join(root.path, relative));
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(text);
}

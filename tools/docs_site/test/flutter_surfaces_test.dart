import 'dart:convert';
import 'dart:io';

import 'package:bull_docs_site/src/flutter_catalog.dart';
import 'package:bull_docs_site/src/flutter_surfaces.dart';
import 'package:bull_docs_site/src/site_html.dart';
import 'package:html/parser.dart' as html;
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

import 'support.dart';

const _sha = '0123456789012345678901234567890123456789';
const _prefix = '/preview/';
const _manifest = '''
version: 1
entries:
  - id: 'receive-bitcoin'
    flow: 'receive'
    title: 'Receive <Bitcoin>'
    status: 'covered'
    path: '/wallet/receive'
''';
const _main = '''
class BullUiCatalogue {
  Widget build(context) {
    return Widgetbook.material(directories: [
      ...directories,
      WidgetbookComponent(name: 'BullStatusBlock', useCases: [
        WidgetbookUseCase(name: 'Connection states', builder: connectionStatus),
      ]),
      WidgetbookFolder(name: 'Pages', children: [
        WidgetbookComponent(name: 'Receive', useCases: [
          WidgetbookUseCase(name: 'Bitcoin receive', builder: bitcoinReceive)
        ]),
      ]),
    ]);
  }
}
''';
const _registry = '''
final directories = <_widgetbook.WidgetbookNode>[
  _widgetbook.WidgetbookCategory(name: 'Home', children: [
    _widgetbook.WidgetbookFolder(name: 'Status', children: [
      _widgetbook.WidgetbookComponent(name: 'Badge', useCases: [
        _widgetbook.WidgetbookUseCase(name: 'Needs attention!', builder: badge),
      ]),
    ]),
  ]),
];
''';

void main() {
  final catalogue = FlutterCatalog.parse(
    atlasManifest: _manifest,
    widgetbookMain: _main,
    widgetbookRegistry: _registry,
  );
  late Directory temp;
  setUp(() {
    temp = Directory.systemTemp.createTempSync('docs_surfaces-');
    addTearDown(() => temp.deleteSync(recursive: true));
  });

  test('reads the mounted registry and manual Widgetbook cases', () {
    expect(catalogue.atlasIds, {'receive-bitcoin'});
    expect(catalogue.widgetbookPaths, {
      'home/status/badge/needs-attention!',
      'bullstatusblock/connection-states',
      'pages/receive/bitcoin-receive',
    });
    expect(
      () => FlutterCatalog.parse(
        atlasManifest: _manifest,
        widgetbookMain: _main.replaceFirst(
          '...directories',
          '...getDirectories()',
        ),
        widgetbookRegistry: _registry,
      ),
      throwsFormatException,
    );
  });

  void bundled(Directory dir, {required String sha, String? base}) {
    write(dir, 'sha.txt', sha);
    for (final surface in surfacePaths.keys) {
      write(
        dir,
        '$surface/index.html',
        '<base href="${base ?? '$_prefix$surface/$sha/'}"><script src="flutter_bootstrap.js"></script>',
      );
      write(dir, '$surface/flutter_bootstrap.js', '');
      write(dir, '$surface/main.dart.js', '');
      write(
        dir,
        '$surface/canvaskit/chromium/canvaskit.wasm',
        'binary fixture',
      );
    }
  }

  test('stages revision-isolated resources and indexable cards', () {
    final bundle = Directory(p.join(temp.path, 'bundle'));
    final site = Directory(p.join(temp.path, 'site'));
    bundled(bundle, sha: _sha);
    stageFlutterSurfaces(
      bundle: bundle,
      site: site,
      catalog: catalogue,
      commit: _sha,
      prefix: _prefix,
    );
    write(site, 'assets/bull.css', '');
    write(site, 'assets/nav.js', '');
    write(site, 'index.html', '<title>Site home</title>');
    for (final surface in surfacePaths.keys) {
      final launch = html.parse(
        File(p.join(site.path, surface, 'index.html')).readAsStringSync(),
      );
      expect(
        launch.querySelector('.bull-flutter-header a')?.attributes['href'],
        _prefix,
      );
      expect(
        launch.querySelector('title')?.text,
        'BULL ${surfacePaths[surface]}',
      );
      expect(
        launch.querySelector('#bull-flutter-host #launch-status'),
        isNotNull,
      );
      final release = File(p.join(site.path, surface, 'release.json'))
          .readAsStringSync();
      expect(jsonDecode(release), {'sha': _sha});
      final inner = File(p.join(site.path, surface, _sha, 'index.html'))
          .readAsStringSync();
      expect(inner, contains('data-pagefind-ignore="all"'));
      expect(
        File(
          p.join(site.path, surface, _sha, 'canvaskit/chromium/canvaskit.wasm'),
        ).readAsStringSync(),
        'binary fixture',
      );
    }
    final card = html.parse(
      File(p.join(site.path, 'explore/atlas/receive-bitcoin.html'))
          .readAsStringSync(),
    );
    expect(
      card.querySelector('main[data-pagefind-body] h1')?.text,
      'Receive <Bitcoin>',
    );
    expect(
      card.querySelector('main a')?.attributes['href'],
      '${_prefix}atlas/?entry=receive-bitcoin',
    );
    expect(
      (HtmlSite(site, _prefix, surfaces: catalogue)..check()).errors,
      isEmpty,
    );
  });

  test('rejects a missing surface, a stale SHA and a different build base', () {
    final bundle = Directory(p.join(temp.path, 'bundle'));
    final site = Directory(p.join(temp.path, 'site'));
    void stage() => stageFlutterSurfaces(
      bundle: bundle,
      site: site,
      catalog: catalogue,
      commit: _sha,
      prefix: _prefix,
    );
    bundled(bundle, sha: 'wrong');
    expect(stage, throwsStateError);
    bundled(bundle, sha: _sha, base: '/other-atlas/');
    expect(stage, throwsStateError);
    bundled(bundle, sha: _sha);
    Directory(p.join(bundle.path, 'catalogue')).deleteSync(recursive: true);
    expect(stage, throwsStateError);
  });

  test('validates exact surface routes without weakening ordinary anchors', () {
    write(temp, 'atlas/index.html', '<h1 id="real">Title</h1>');
    write(temp, 'catalogue/index.html', '<h1 id="real">Title</h1>');
    write(temp, 'page.html', '<h1 id="real">Title</h1>');
    write(temp, 'index.html', '''
<a href="atlas/?entry=receive-bitcoin">Atlas OK</a>
<a href="atlas/?entry=nonexistent">Atlas bad</a>
<a href="catalogue/#/?path=pages%2Freceive%2Fbitcoin-receive">Case OK</a>
<a href="catalogue/#/?path=does%2Fnot%2Fexist">Case bad</a>
<a href="catalogue/#/?path=pages%2Freceive%2Fbitcoin-receive&amp;path=other">Case duplicate</a>
<a href="catalogue/#real">Catalogue ordinary anchor</a>
<a href="page.html#real">Anchor OK</a>
<a href="page.html#missing">Anchor bad</a>
''');
    final checked = HtmlSite(temp, _prefix, surfaces: catalogue)..check();
    expect(checked.errors, hasLength(4));
    expect(
      checked.errors,
      containsAll([
        contains('entry=nonexistent'),
        contains('path=does%2Fnot%2Fexist'),
        contains('&path=other'),
        contains('no ID "missing"'),
      ]),
    );
  });

  test(
    'every tracked surface symlink target alone triggers the Flutter job',
    () {
      final root = p.normalize(p.absolute('../..'));
      final workflow = loadYaml(
        File(p.join(root, '.github/workflows/docs-site.yml'))
            .readAsStringSync(),
      ) as YamlMap;
      final steps = workflow['jobs']['revision']['steps'] as YamlList;
      final scope = steps.cast<YamlMap>().singleWhere(
        (step) => step['id'] == 'scope',
      );
      String git(String directory, List<String> args) {
        final result = Process.runSync('git', ['-C', directory, ...args]);
        expect(result.exitCode, 0, reason: '${result.stderr}');
        return result.stdout as String;
      }

      final targets = <String>{};
      for (final entry in git(root, [
        'ls-files',
        '--stage',
        '-z',
        '--',
        'packages/atlas',
        'packages/bull_ui',
        'packages/bull_ui_catalogue',
        'packages/primitives',
      ]).split('\x00').where((entry) => entry.startsWith('120000 '))) {
        final link = entry.substring(entry.indexOf('\t') + 1);
        final source = Link(p.join(root, link));
        for (final target in {
          p.normalize(p.join(p.dirname(source.path), source.targetSync())),
          source.resolveSymbolicLinksSync(),
        }) {
          expect(p.isWithin(root, target), isTrue, reason: link);
          final relative = p.relative(target, from: root);
          // Query the tracked target itself (or its contents for a directory).
          final tracked = git(root, [
            'ls-files',
            '-z',
            '--',
            relative,
          ]).split('\x00').where((path) => path.isNotEmpty);
          expect(tracked, isNotEmpty, reason: '$link → $relative');
          targets.addAll(tracked);
        }
      }
      expect(
        targets,
        containsAll([
          'assets/backgrounds/bg_instant_wallet.png',
          'assets/backgrounds/bg_secure_wallet.png',
          'assets/logos/bb-logo-small.png',
        ]),
      );

      git(temp.path, ['init', '-q']);
      void commit(String message) => git(temp.path, [
        '-c',
        'user.name=Test',
        '-c',
        'user.email=test@example.invalid',
        '-c',
        'commit.gpgsign=false',
        'commit',
        '--allow-empty',
        '-qm',
        message,
      ]);
      commit('base');
      final output = File(p.join(temp.path, 'output'));
      for (final target in [...targets, 'docs/unrelated.md']) {
        write(temp, target, 'fixture');
        git(temp.path, ['add', '--', target]);
        commit('change $target');
        final sha = git(temp.path, ['rev-parse', 'HEAD']).trim();
        if (output.existsSync()) output.deleteSync();
        final result = Process.runSync(
          'bash',
          ['-e', '-o', 'pipefail', '-c', scope['run'] as String],
          workingDirectory: temp.path,
          environment: {
            'GITHUB_EVENT_NAME': 'pull_request',
            'GITHUB_SHA': sha,
            'GITHUB_OUTPUT': output.path,
            'RUNNER_TEMP': temp.path,
          },
        );
        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(output.readAsLinesSync(), [
          'sha=$sha',
          'flutter=${targets.contains(target)}',
        ], reason: target);
      }
    },
  );

  test(
    'Pages assembly gate accepts only successful builds or omitted PR surfaces',
    () {
      final workflow = loadYaml(
        File('../../.github/workflows/docs-site.yml').readAsStringSync(),
      ) as YamlMap;
      final steps = workflow['jobs']['build']['steps'] as YamlList;
      final gate = steps.cast<YamlMap>().singleWhere(
        (step) => step['id'] == 'surfaces',
      );
      final output = File(p.join(temp.path, 'output'));
      for (final (event, expected, status, include) in [
        ('pull_request', 'false', 'skipped', 'false'),
        ('pull_request', 'true', 'success', 'true'),
        ('pull_request', 'true', 'failure', null),
        ('push', 'true', 'success', 'true'),
        ('push', 'false', 'skipped', null),
        ('push', 'true', 'skipped', null),
        ('push', 'true', 'cancelled', null),
      ]) {
        if (output.existsSync()) output.deleteSync();
        final result = Process.runSync(
          'bash',
          ['-e', '-o', 'pipefail', '-c', gate['run'] as String],
          environment: {
            'GITHUB_EVENT_NAME': event,
            'EXPECTED': expected,
            'RESULT': status,
            'ARTIFACT_ID': '123',
            'GITHUB_OUTPUT': output.path,
          },
        );
        expect(
          result.exitCode == 0,
          include != null,
          reason: '$event $expected $status',
        );
        expect(
          output.existsSync() ? output.readAsStringSync().trim() : null,
          include == null ? null : 'include=$include',
        );
      }
    },
  );
}

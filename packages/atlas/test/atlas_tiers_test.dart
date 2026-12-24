import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import '../tool/atlas_paths.dart';
import '../tool/check_web_plugin_registrant.dart';
import 'page_libraries.dart';

/// The packages an atlas source may import on the web tier.
///
/// The web build publishes the whole atlas as static HTML, so everything it
/// reaches has to compile for the browser. Owners' page barrels are discovered
/// separately and runtime feature packages are forbidden in both tiers.
const Set<String> _webTierPackages = {
  'bull_ui',
  'flutter',
  'go_router',
  'material_ui',
  'primitives',
};

/// Holds the two frame tiers apart, statically and without a browser.
///
/// It walks the import closure of `lib/main.dart` with `package:analyzer`,
/// following the default branch of every conditional import — that is the
/// branch the web build actually loads, because `dart.library.io` is false in
/// the browser. So `atlas_frames_web.dart` is in the closure and
/// `atlas_frames_io.dart` is not: a desktop frame re-attached to the web tier
/// changes the URI and the test fails.
///
/// Only sources inside this package are walked; an import of another package
/// is recorded, checked against [_webTierPackages], and not descended into. A
/// feature package can therefore only be reached by a direct import in an
/// atlas source, which is exactly the regression to catch.
void main() {
  test('the transitive web plugin manifest closure is locked', () {
    expect(_webPlugins(), {'sensors_plus', 'share_plus', 'url_launcher_web'});
  });

  test('the generated web registrant matches the lock when built', () {
    for (final file in atlasWebPluginRegistrants()) {
      expect(
        webPluginRegistrantErrors(
          parseWebPluginRegistrant(file.readAsStringSync()),
        ),
        isEmpty,
        reason: file.path,
      );
    }
  });

  test(
    'the registrant parser reads import URIs and actual registration calls',
    () {
      const source = '''
// @dart = 2.13

import 'package:sensors_plus/src/sensors_plus_web.dart';
import 'package:url_launcher_web/url_launcher_web.dart';
import 'package:share_plus/src/share_plus_web.dart';
import 'package:flutter_web_plugins/flutter_web_plugins.dart';

void registerPlugins([final Registrar? pluginRegistrar]) {
  final Registrar registrar = pluginRegistrar ?? webPluginRegistrar;
  WebSensorsPlugin.registerWith(registrar);
  UrlLauncherPlugin.registerWith(registrar);
  SharePlusWebPlugin.registerWith(registrar);
  // UnexpectedPlugin.registerWith(registrar);
  registrar.registerMessageHandler();
}
''';
      final parsed = parseWebPluginRegistrant(source);
      expect(parsed.imports, [
        'package:flutter_web_plugins/flutter_web_plugins.dart',
        'package:sensors_plus/src/sensors_plus_web.dart',
        'package:share_plus/src/share_plus_web.dart',
        'package:url_launcher_web/url_launcher_web.dart',
      ]);
      expect(parsed.classes, [
        'SharePlusWebPlugin',
        'UrlLauncherPlugin',
        'WebSensorsPlugin',
      ]);
      expect(webPluginRegistrantErrors(parsed), isEmpty);
      expect(
        webPluginRegistrantErrors(
          parseWebPluginRegistrant(
            source
                .replaceFirst('sensors_plus_web.dart', 'other_sensors.dart')
                .replaceFirst('WebSensorsPlugin', 'UnexpectedPlugin'),
          ),
        ),
        [startsWith('Expected imports'), startsWith('Expected plugin classes')],
      );
    },
  );

  test('neither tier imports a runtime feature or a private pages library', () {
    final pages = pageMembers();
    final runtime = featureMembers().keys.toSet().difference(
      pages.keys.toSet(),
    );
    final root = Directory(
      p.join(atlasRepositoryRoot, 'packages', 'atlas', 'lib'),
    );
    final errors = <String>[];
    for (final file in root.listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      final unit = parseString(
        content: file.readAsStringSync(),
        path: file.path,
      ).unit;
      for (final directive in unit.directives.whereType<NamespaceDirective>()) {
        for (final text in [
          directive.uri.stringValue,
          ...directive.configurations.map((config) => config.uri.stringValue),
        ].whereType<String>()) {
          final uri = Uri.parse(text);
          if (uri.scheme == 'package') {
            final name = uri.pathSegments.firstOrNull;
            if (runtime.contains(name) ||
                name == 'bb_mobile' ||
                (pages.containsKey(name) &&
                    text != 'package:$name/$name.dart')) {
              errors.add('${file.path}: $text');
            }
          } else if (!uri.hasScheme || uri.scheme == 'file') {
            final target = file.uri.resolveUri(uri).toFilePath();
            if (p.isWithin(p.join(atlasRepositoryRoot, 'features'), target) ||
                p.isWithin(p.join(atlasRepositoryRoot, 'lib'), target)) {
              errors.add('${file.path}: $text');
            }
          }
        }
      }
    }
    expect(errors, isEmpty, reason: errors.join('\n'));
  });

  test('the placeholder names the desktop build per entry, never per tier', () {
    final pane = File(
      p.join(
        atlasRepositoryRoot,
        'packages',
        'atlas',
        'lib',
        'viewer',
        'atlas_frame_pane.dart',
      ),
    ).readAsStringSync();

    expect(
      pane,
      contains('atlasDesktopOnlyFrameIds'),
      reason:
          'An unframed entry may only point at `make atlas-run` when the '
          'desktop tier really frames it; that list is the source of truth.',
    );
    expect(
      pane,
      isNot(contains('atlasHasDesktopFrames')),
      reason:
          'The tier flag is false for the whole web build, so branching the '
          'hint on it told every web reader to run a desktop build that shows '
          'the same placeholder.',
    );
  });

  test('the web tier imports only packages that compile for the browser', () {
    final packageRoot = p.join(atlasRepositoryRoot, 'packages', 'atlas');
    final libDir = p.join(packageRoot, 'lib');
    final entrypoint = p.join(libDir, 'main.dart');
    expect(File(entrypoint).existsSync(), isTrue, reason: entrypoint);

    final queue = <String>[entrypoint];
    final visited = <String>{};
    final closure = <String>{};
    final externalImports = <String, String>{}; // URI -> first importer
    final pageBarrels = {
      for (final name in pageMembers().keys) 'package:$name/$name.dart',
    };
    final unresolved = <String>[];

    while (queue.isNotEmpty) {
      final file = p.normalize(queue.removeLast());
      if (!visited.add(file)) continue;
      final relative = p.posix.joinAll(
        p.split(p.relative(file, from: packageRoot)),
      );
      closure.add(relative);

      final unit = parseString(
        content: File(file).readAsStringSync(),
        path: file,
        throwIfDiagnostics: false,
      ).unit;

      for (final uri in _loadedUris(unit)) {
        if (uri.startsWith('dart:')) continue;
        if (uri.startsWith('package:')) {
          final path = uri.substring('package:'.length);
          final name = path.split('/').first;
          if (name == 'atlas') {
            final target = p.join(
              libDir,
              p.joinAll(p.split(path.substring('atlas/'.length))),
            );
            if (File(target).existsSync()) {
              queue.add(target);
            } else {
              unresolved.add('$relative -> $uri');
            }
          } else {
            externalImports.putIfAbsent(uri, () => relative);
          }
          continue;
        }
        final target = p.normalize(p.join(p.dirname(file), uri));
        if (File(target).existsSync()) {
          queue.add(target);
        } else {
          unresolved.add('$relative -> $uri');
        }
      }
    }

    expect(
      unresolved,
      isEmpty,
      reason:
          'The web closure has an import that does not resolve:\n'
          '${unresolved.join('\n')}',
    );

    final denied = [
      for (final MapEntry(key: uri, value: importer) in externalImports.entries)
        if (!_webTierPackages.contains(Uri.parse(uri).pathSegments.first) &&
            !pageBarrels.contains(uri))
          '$importer imports $uri',
    ];
    expect(
      denied,
      isEmpty,
      reason:
          'The web tier may only import ${_webTierPackages.join(', ')}; '
          'and the public barrels of visual feature members:\n${denied.join('\n')}',
    );

    expect(
      closure,
      contains('lib/frames/atlas_frames_web.dart'),
      reason: 'main.dart must reach the web tier through atlas_frames.dart',
    );
    expect(
      closure,
      contains('lib/frames/pages/atlas_pages.dart'),
      reason: 'The web tier renders the shared visual pages',
    );
    expect(
      closure,
      isNot(contains('lib/frames/atlas_frames_io.dart')),
      reason:
          'The web build loads the default branch of the import in '
          'lib/frames/atlas_frames.dart, never the dart.library.io one.',
    );
    expect(
      closure,
      contains('lib/frames/pages/wallet_home_frame.dart'),
      reason: 'The shared wallet home frame renders on web.',
    );
  });
}

/// Flutter registers reachable implementations, not only direct plugin
/// imports. Walk the resolved production graph, ignoring dev dependencies and
/// platform entries which only nominate a default implementation package.
Set<String> _webPlugins() {
  final config = File(
    p.join(atlasRepositoryRoot, '.dart_tool', 'package_config.json'),
  );
  final decoded = jsonDecode(config.readAsStringSync()) as Map<String, dynamic>;
  final roots = {
    for (final package
        in (decoded['packages'] as List).cast<Map<String, dynamic>>())
      package['name'] as String: config.uri.resolve(
        package['rootUri'] as String,
      ),
  };
  final visited = <String>{};
  final pending = ['atlas'];
  final plugins = <String>{};
  final runtimes = featureMembers().keys.toSet().difference(
    pageMembers().keys.toSet(),
  );
  while (pending.isNotEmpty) {
    final name = pending.removeLast();
    if (!visited.add(name)) continue;
    if (name == 'bb_mobile' || runtimes.contains(name)) {
      fail('Atlas transitively depends on runtime package $name');
    }
    final root = roots[name];
    if (root == null) {
      fail(
        '$name is reachable from Atlas but missing from package_config.json',
      );
    }
    final manifest = loadYaml(
      File(p.join(root.toFilePath(), 'pubspec.yaml')).readAsStringSync(),
    ) as YamlMap;
    final dependencies = manifest['dependencies'] as YamlMap?;
    if (dependencies != null) pending.addAll(dependencies.keys.cast<String>());
    final flutter = manifest['flutter'] as YamlMap?;
    final plugin = flutter?['plugin'] as YamlMap?;
    final platforms = plugin?['platforms'] as YamlMap?;
    final web = platforms?['web'] as YamlMap?;
    if (web != null &&
        (web.containsKey('pluginClass') ||
            web.containsKey('dartPluginClass'))) {
      plugins.add(name);
    }
  }
  return plugins;
}

/// The URIs the web build loads from [unit]: every import and export, except
/// the conditional alternative of each directive.
///
/// `import 'web.dart' if (dart.library.io) 'io.dart'` declares two URIs; the
/// browser evaluates `dart.library.io` to false and never loads the second.
Set<String> _loadedUris(CompilationUnit unit) {
  final uris = <String>{};
  for (final directive in unit.directives) {
    final uri = switch (directive) {
      ImportDirective(:final uri) => uri.stringValue,
      ExportDirective(:final uri) => uri.stringValue,
      _ => null,
    };
    if (uri != null) uris.add(uri);
  }
  return uris;
}

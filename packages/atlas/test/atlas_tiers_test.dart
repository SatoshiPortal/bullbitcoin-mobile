import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../tool/atlas_paths.dart';

/// The packages an atlas source may import on the web tier.
///
/// The web build publishes the whole atlas as static HTML, so everything it
/// reaches has to compile for the browser: the SDK, the design system, and
/// `bull_ui/pages.dart` — the presentational pages the app and the atlas share.
/// An app feature package reaches drift, sqlite3, OS secure storage or the Rust
/// bridge, none of which the browser has; those frames are attached in
/// `atlas_frames_io.dart` instead.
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
    final externalImports = <String, String>{}; // package -> first importer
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
            externalImports.putIfAbsent(name, () => relative);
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
      for (final MapEntry(key: name, value: importer)
          in externalImports.entries)
        if (!_webTierPackages.contains(name))
          '$importer imports package:$name/...',
    ];
    expect(
      denied,
      isEmpty,
      reason:
          'The web tier may only import ${_webTierPackages.join(', ')}; '
          'anything else has to compile for the browser, and an app feature '
          'package does not. Attach that frame in '
          'lib/frames/atlas_frames_io.dart instead:\n${denied.join('\n')}',
    );

    expect(
      closure,
      contains('lib/frames/atlas_frames_web.dart'),
      reason: 'main.dart must reach the web tier through atlas_frames.dart',
    );
    expect(
      closure,
      contains('lib/frames/pages/atlas_pages.dart'),
      reason: 'The web tier renders the shared bull_ui pages',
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

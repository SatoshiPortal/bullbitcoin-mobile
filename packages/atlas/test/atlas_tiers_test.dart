import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../tool/atlas_paths.dart';

/// App feature packages the web tier must never reach.
///
/// Each of them pulls a native dependency (drift, sqlite, platform channels,
/// the Rust bridge) that cannot compile for the browser. The web build exists
/// precisely because `atlas_frames_web.dart` imports none of them.
const Set<String> _deniedPackages = {
  'overview',
  'sync',
  'swaps',
  'swap_feature',
  'silent',
  'secrets',
  'preferences',
  'bitcoin_price',
  'bb_mobile',
};

/// Holds the two frame tiers apart, statically and without a browser.
///
/// It walks the import closure of `lib/main.dart` with `package:analyzer`,
/// following the default branch of every conditional import — that is the
/// branch the web build actually loads, because `dart.library.io` is false in
/// the browser. So `atlas_frames_web.dart` is in the closure and
/// `atlas_frames_io.dart` is not: a real frame re-attached to the web tier
/// changes the URI and the test fails.
///
/// Only sources inside this package are walked; an import of another package
/// is recorded, checked against [_deniedPackages], and not descended into. A
/// feature package can therefore only be reached by a direct import in an
/// atlas source, which is exactly the regression to catch.
void main() {
  test('the web tier never imports an app feature package', () {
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
        if (_deniedPackages.contains(name))
          '$importer imports package:$name/...',
    ];
    expect(
      denied,
      isEmpty,
      reason:
          'The web tier must stay buildable without the app features '
          '(lib/frames/atlas_frames_web.dart). Attach the real frame in '
          'lib/frames/atlas_frames_io.dart instead:\n${denied.join('\n')}',
    );

    expect(
      closure,
      contains('lib/frames/atlas_frames_web.dart'),
      reason: 'main.dart must reach the web tier through atlas_frames.dart',
    );
    expect(
      closure,
      isNot(contains('lib/frames/atlas_frames_io.dart')),
      reason:
          'The web build loads the default branch of the import in '
          'lib/frames/atlas_frames.dart, never the dart.library.io one.',
    );
    expect(
      closure.where((file) => file.startsWith('lib/frames/wallet_home/')),
      isEmpty,
      reason: 'The real frames belong to the desktop tier.',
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

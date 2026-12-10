import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// The packages a page may depend on.
///
/// `lib/pages/` is the tier the app and the dev atlas render from the same
/// source, and the atlas compiles it for the browser. Every package here
/// compiles for the web, so adding one is a decision about the web build rather
/// than a convenience. This guard sees direct directives only; the real
/// guarantee is the atlas web build (`make atlas-web`), which CI runs.
const Set<String> _allowedPackages = {
  'flutter',
  'flutter_localizations',
  'material_ui',
  'cupertino_ui',
  'bull_ui',
  'primitives',
};

/// `dart:` libraries that exist only on a platform the browser does not have.
///
/// A page that imports one of them cannot compile for the atlas web build, and
/// on the app side it would smuggle I/O into a presentational widget.
const Set<String> _platformOnlyLibraries = {
  'dart:io',
  'dart:ffi',
  'dart:html',
  'dart:mirrors',
};

/// `import`/`export` directives with their URI, one match per directive.
final _directive = RegExp(
  r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''',
  multiLine: true,
);

void main() {
  // The workspace can run this test from the app root or the member.
  final cwd = Directory.current.path;
  final workspaceMember = p.join(cwd, 'packages', 'bull_ui');
  final packageRoot = File(p.join(workspaceMember, 'pubspec.yaml')).existsSync()
      ? workspaceMember
      : cwd;
  final pagesRoot = p.join(packageRoot, 'lib', 'pages');

  test('the pages live inside the design system, not in their own member', () {
    expect(
      Directory(pagesRoot).existsSync(),
      isTrue,
      reason: 'The bull_ui page sources must be next to the pages barrel.',
    );
    // A member exists when it declares itself: an empty directory left behind
    // by a checkout or a stale `.dart_tool` is not the member coming back.
    expect(
      File(p.join(packageRoot, '..', 'bull_pages', 'pubspec.yaml'))
          .existsSync(),
      isFalse,
      reason:
          'A page is bull_ui presentation: one home, one barrel '
          '(package:bull_ui/pages.dart), one dependency set.',
    );
    expect(
      File(p.join(packageRoot, 'lib', 'pages.dart')).existsSync(),
      isTrue,
      reason: 'Consumers import package:bull_ui/pages.dart, never lib/pages/.',
    );
  });

  test('no page imports a platform-only library or an unlisted package', () {
    final pages = Directory(pagesRoot);

    final offenders = <String>[];
    for (final file in pages.listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      final relative = p.relative(file.path, from: packageRoot);
      for (final match in _directive.allMatches(file.readAsStringSync())) {
        final uri = match.group(1) ?? '';
        if (uri.startsWith('dart:')) {
          if (_platformOnlyLibraries.contains(uri)) {
            offenders.add('$relative imports $uri');
          }
          continue;
        }
        if (!uri.startsWith('package:')) continue;
        final name = uri.substring('package:'.length).split('/').first;
        if (name == 'bull_ui') continue;
        if (!_allowedPackages.contains(name)) {
          offenders.add('$relative imports package:$name/...');
        }
      }
    }

    expect(
      offenders,
      isEmpty,
      reason:
          'A page stays presentational and web-compilable: it imports the '
          'design system and the SDK, never a feature package or a '
          'platform-only library. Move the behaviour to the owning feature and '
          'pass its result in:\n${offenders.join('\n')}',
    );
  });
}

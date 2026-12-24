import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'legacy_page_paths.dart';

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

/// `import`/`export` directives up to their terminating semicolon, including
/// any conditional configuration clauses (`if (...) '...'`).
final _directiveStatement = RegExp(
  r'''(?:^|\n)\s*(?:import|export)\s+([^;]+);''',
);

final _quotedUri = RegExp(r'''['"]([^'"]+)['"]''');

/// Extracts all URIs (primary and conditional) from `import`/`export`
/// directives in [source] and returns boundary violations for [relativePosix].
List<String> _checkPageDirectives(
  String relativePosix,
  String source, {
  bool ignoreAllowlists = false,
}) {
  final offenders = <String>[];
  for (final stmt in _directiveStatement.allMatches(source)) {
    final body = stmt.group(1) ?? '';
    for (final uriMatch in _quotedUri.allMatches(body)) {
      final rawUri = uriMatch.group(1) ?? '';
      if (rawUri.startsWith('dart:')) {
        if (_platformOnlyLibraries.contains(rawUri)) {
          offenders.add('$relativePosix imports $rawUri');
        }
        continue;
      }

      final String canonicalUri;
      if (rawUri.startsWith('package:')) {
        final rest = rawUri.substring('package:'.length);
        final slash = rest.indexOf('/');
        if (slash < 0) {
          canonicalUri = rawUri;
        } else {
          final pkg = rest.substring(0, slash);
          final inner = p.posix.normalize(rest.substring(slash + 1));
          canonicalUri = 'package:$pkg/$inner';
        }
      } else {
        final resolved = p.posix.normalize(
          p.posix.join(p.posix.dirname(relativePosix), rawUri),
        );
        if (resolved.startsWith('lib/')) {
          canonicalUri = 'package:bull_ui/${resolved.substring('lib/'.length)}';
        } else {
          continue;
        }
      }

      final name = canonicalUri.substring('package:'.length).split('/').first;
      if (name == 'bull_ui') {
        final isInternal =
            canonicalUri.startsWith('package:bull_ui/src/') ||
            canonicalUri == 'package:bull_ui/app_theme.dart';
        if (isInternal &&
            (ignoreAllowlists ||
                (!_fmInternalImportAllowlist.contains(relativePosix) &&
                    !_deferredUntilFmBarrelExport.contains(relativePosix)))) {
          offenders.add('$relativePosix imports internal $canonicalUri');
        }
        continue;
      }
      if (!_allowedPackages.contains(name)) {
        offenders.add('$relativePosix imports package:$name/...');
      }
    }
  }
  return offenders;
}

/// Pages currently modified by active Field Manual PRs (#3889, #3891, #3890).
/// Remove an entry once its owning PR cleans up its boundary import. This is
/// a ceiling allowlist: removing an import early does not fail this test.
const Set<String> _fmInternalImportAllowlist = {
  'lib/pages/onboarding/onboarding_physical_recovery_page.dart',
  'lib/pages/settings/log_settings_page.dart',
  'lib/pages/settings/settings_list_page.dart',
};

/// Non-FM pages temporarily keeping a single `src/` import because exporting
/// `BullRefreshLineAnchor` / `picker_choice.dart` from `bull_ui.dart` triggers
/// fatal `unnecessary_import` infos inside the 3 FM settings pages above.
const Set<String> _deferredUntilFmBarrelExport = {
  'lib/pages/coins/coins_page.dart',
  'lib/pages/exchange/exchange_dashboard_page.dart',
};

Set<String> _pagePaths(Directory pages, String packageRoot) =>
    !pages.existsSync()
    ? const <String>{}
    : {
        for (final file
            in pages
                .listSync(recursive: true, followLinks: false)
                .whereType<File>())
          p.posix.joinAll(p.split(p.relative(file.path, from: packageRoot))),
      };

void main() {
  // The workspace can run this test from the app root or the member.
  final cwd = Directory.current.path;
  final workspaceMember = p.join(cwd, 'packages', 'bull_ui');
  final packageRoot = File(p.join(workspaceMember, 'pubspec.yaml')).existsSync()
      ? workspaceMember
      : cwd;
  final pages = Directory(p.join(packageRoot, 'lib', 'pages'));

  test('the legacy page directory matches its frozen inventory', () {
    // A member exists when it declares itself: an empty directory left behind
    // by a checkout or a stale `.dart_tool` is not the member coming back.
    expect(
      File(p.join(packageRoot, '..', 'bull_pages', 'pubspec.yaml'))
          .existsSync(),
      isFalse,
      reason: 'A page belongs to its feature, never to a global pages member.',
    );
    expect(
      _pagePaths(pages, packageRoot),
      legacyPagePaths,
      reason:
          'Add new screens to features/<owner>/pages, not the legacy kit. '
          'Remove migrated paths from the frozen inventory in the same change.',
    );
  });

  test('no page imports a platform-only library or an unlisted package', () {
    final offenders = <String>[];
    final allowlistedSeen = <String>{};
    for (final relative in _pagePaths(pages, packageRoot)) {
      if (!relative.endsWith('.dart')) continue;
      final file = File(p.joinAll([packageRoot, ...p.posix.split(relative)]));
      final source = file.readAsStringSync();
      offenders.addAll(_checkPageDirectives(relative, source));
      if (_fmInternalImportAllowlist.contains(relative) ||
          _deferredUntilFmBarrelExport.contains(relative)) {
        final rawOffenders = _checkPageDirectives(
          relative,
          source,
          ignoreAllowlists: true,
        );
        if (rawOffenders.isNotEmpty) allowlistedSeen.add(relative);
      }
    }

    final staleAllowlist = {
      ..._fmInternalImportAllowlist,
      ..._deferredUntilFmBarrelExport,
    }.difference(allowlistedSeen).toList()..sort();

    expect(
      staleAllowlist,
      isEmpty,
      reason:
          'Remove allowlisted pages that no longer exist or import bull_ui internals:\n'
          '${staleAllowlist.join('\n')}',
    );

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

  test(
    'resolves relative and conditional imports while allowing public barrel',
    () {
      const page = 'lib/pages/settings/sample_page.dart';
      expect(
        _checkPageDirectives(
          page,
          "import '../../src/theme/bull_theme.dart';\n",
        ),
        contains(
          '$page imports internal package:bull_ui/src/theme/bull_theme.dart',
        ),
      );
      expect(
        _checkPageDirectives(
          page,
          "import '../../bull_ui.dart' if (dart.library.io) '../../app_theme.dart';\n",
        ),
        contains('$page imports internal package:bull_ui/app_theme.dart'),
      );
      expect(
        _checkPageDirectives(
          page,
          "import '../../bull_ui.dart';\nimport 'package:bull_ui/bull_ui.dart';\n",
        ),
        isEmpty,
      );
      expect(
        _checkPageDirectives(
          page,
          "import 'package:bull_ui/pages/../src/theme/bull_theme.dart';\n"
          "export 'package:bull_ui/bull_ui.dart' if (dart.library.io) 'package:bull_ui/./app_theme.dart';\n",
        ),
        containsAll([
          '$page imports internal package:bull_ui/src/theme/bull_theme.dart',
          '$page imports internal package:bull_ui/app_theme.dart',
        ]),
      );
    },
  );
}

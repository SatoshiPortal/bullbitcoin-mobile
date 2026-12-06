import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// The app atlas is a dev tool: the release app must never reach it.
///
/// `lib/main_atlas.dart` and `lib/atlas/` are the only allowed entry points.
/// Any other production source that imports the atlas would compile the
/// viewer (and its fixtures) into the shipped app.
void main() {
  test('no production source outside lib/atlas imports the atlas', () {
    const atlasRoot = 'lib/atlas/';
    const devEntrypoint = 'lib/main_atlas.dart';
    const appPackage = 'package:bb_mobile/';

    final violations = <String>[];
    for (final root in ['lib', 'features', 'packages']) {
      for (final entity in Directory(root).listSync(recursive: true)) {
        if (entity is! File || p.extension(entity.path) != '.dart') continue;
        final path = p.normalize(entity.path);
        if (path.startsWith(atlasRoot) || path == devEntrypoint) continue;

        final unit = parseString(
          content: entity.readAsStringSync(),
          path: path,
          throwIfDiagnostics: false,
        ).unit;
        for (final directive in unit.directives) {
          final uris = switch (directive) {
            ImportDirective(:final uri) || ExportDirective(:final uri) => [uri],
            _ => const <StringLiteral>[],
          };
          for (final uri in uris) {
            final reference = uri.stringValue;
            if (reference == null) continue;
            final target = reference.startsWith(appPackage)
                ? p.posix.join('lib', reference.substring(appPackage.length))
                : p.posix.normalize(
                    p.posix.join(p.posix.dirname(path), reference),
                  );
            if (target.startsWith(atlasRoot)) {
              violations.add('$path imports $reference');
            }
          }
        }
      }
    }

    expect(
      violations,
      isEmpty,
      reason:
          'the app atlas is dev-only (lib/main_atlas.dart); remove these '
          'imports:\n${violations.join('\n')}',
    );
  });
}

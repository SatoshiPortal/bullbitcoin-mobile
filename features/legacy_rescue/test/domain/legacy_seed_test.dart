import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:flutter_test/flutter_test.dart';

/// The custody invariant of the rescued handle, as an assertion rather than
/// prose.
///
/// It reads `lib/` the way a reviewer would: the words of a rescued phrase are
/// reachable only through the sealed extension the package's own view uses, so
/// no host holding a [LegacySeed] holds its phrase.
void main() {
  /// The package's own source, found from the repository root so the invariant
  /// reads the same file whatever directory the test runner was started from.
  File source(String path) {
    var root = Directory.current;
    while (!File('${root.path}/features/legacy_rescue/pubspec.yaml')
        .existsSync()) {
      if (root.path == root.parent.path) {
        throw StateError('no repository root above ${Directory.current.path}');
      }
      root = root.parent;
    }
    return File('${root.path}/features/legacy_rescue/$path');
  }

  test('a legacy seed handle has no material accessor', () {
    final unit = parseString(
      content: source('lib/src/domain/legacy_seed.dart').readAsStringSync(),
    ).unit;
    final seed = unit.declarations.whereType<ClassDeclaration>().singleWhere(
      (declaration) => declaration.namePart.typeName.lexeme == 'LegacySeed',
    );
    final members = switch (seed.body) {
      BlockClassBody(:final members) => members,
      EmptyClassBody() => const <ClassMember>[],
    };

    final exposed = <String>[];
    for (final member in members) {
      switch (member) {
        case FieldDeclaration(:final fields):
          for (final variable in fields.variables) {
            final name = variable.name.lexeme;
            if (!name.startsWith('_')) exposed.add(name);
          }
        case MethodDeclaration(:final name) when !name.lexeme.startsWith('_'):
          exposed.add(name.lexeme);
        case ConstructorDeclaration():
          break;
        default:
          break;
      }
    }

    expect(
      exposed,
      unorderedEquals(['fingerprint', 'hasPassphrase', 'isCurrent']),
      reason:
          'LegacySeed exposes identity and the requirement flag only, never '
          'its words or a passphrase',
    );
  });
}

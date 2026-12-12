import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the Data backup capability has no public constructor', () {
    final unit = parseString(
      content: File('features/backup_metadata/lib/src/backup_metadata.dart')
          .readAsStringSync(),
    ).unit;
    final capability = unit.declarations
        .whereType<ClassDeclaration>()
        .singleWhere(
          (node) => node.namePart.typeName.lexeme == 'BackupMetadata',
        );
    final constructors = capability.body.members
        .whereType<ConstructorDeclaration>()
        .map((ctor) => ctor.name?.lexeme ?? 'new');
    expect(constructors, isNotEmpty, reason: 'No implicit public constructor');
    expect(constructors, everyElement(startsWith('_')));
  });
}

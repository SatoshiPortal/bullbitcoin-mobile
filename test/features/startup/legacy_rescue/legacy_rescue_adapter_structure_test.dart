import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:flutter_test/flutter_test.dart';

/// The one structural property of the adapter that a behavioural test cannot
/// observe: what it keeps between two requests.
///
/// A cached `LegacySeedEntry` holds a wallet's words, passphrase or bytes, and
/// nothing outside the adapter can see that retention or its absence. This test
/// reads the adapter's own source, so a future change that caches the inventory
/// again fails here instead of shipping.
void main() {
  final path = 'features/startup/lib/src/data/legacy_rescue_adapter.dart';

  CompilationUnit parse() => parseString(
    content: File(path).readAsStringSync(),
    path: path,
    throwIfDiagnostics: false,
  ).unit;

  ClassDeclaration adapter() {
    return parse().declarations.whereType<ClassDeclaration>().firstWhere(
      (declaration) =>
          declaration.namePart.typeName.lexeme == 'LegacyRescueAdapter',
    );
  }

  Iterable<String> fieldTypes(ClassDeclaration declaration) sync* {
    for (final member in declaration.body.members) {
      if (member is FieldDeclaration) {
        yield member.fields.type?.toSource() ?? '';
      }
    }
  }

  test('the adapter keeps no seed entry, only the safe projection', () {
    final types = fieldTypes(adapter()).toList();

    expect(
      types.where((type) => type.contains('LegacySeed')),
      isEmpty,
      reason:
          'a retained entry carries the words, passphrase or bytes of a wallet '
          'the user has not opened; only fingerprints, readability and the '
          'recovery kind may outlive a read',
    );

    final projection = parse().declarations
        .whereType<GenericTypeAlias>()
        .firstWhere(
          (declaration) => declaration.name.lexeme == '_EntryMetadata',
        );
    expect(
      types,
      contains('List<_EntryMetadata>'),
      reason: 'the projection is the only thing a read keeps',
    );
    expect(
      projection.type.toSource(),
      allOf(
        contains('bool readable'),
        contains('LegacyRescueRecoveryKind? recovery'),
      ),
      reason: 'readability and the safe kind are what survives a read',
    );
  });

  test('a read hands out at most the entry it was asked for', () {
    final method = adapter().body.members
        .whereType<MethodDeclaration>()
        .firstWhere((member) => member.name.lexeme == '_readInventory');
    final returnType = method.returnType?.toSource() ?? '';

    expect(
      returnType,
      contains('LegacySeedEntry?'),
      reason: 'one entry can leave a read: the wallet whose card asked for it',
    );
    expect(
      returnType,
      isNot(contains('List<')),
      reason: 'the whole inventory must not be handed to the caller',
    );
  });
}

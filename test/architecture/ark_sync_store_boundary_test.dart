import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Spend does not borrow the foreground Sync for freeze reads', () {
    final sources = Directory('packages/spend/lib').listSync(recursive: true);
    expect([
      for (final file in sources.whereType<File>())
        if (file.path.endsWith('.dart'))
          for (final loan in _loans(file.readAsStringSync()))
            '${file.path}: $loan',
    ], isEmpty);
  });

  test('Coins and Labels cannot borrow the foreground Sync', () {
    final syncSource = File('packages/sync/lib/src/public/sync.dart')
        .readAsStringSync();
    final declarations = parseString(content: syncSource).unit.declarations;
    final syncClass = declarations.whereType<ClassDeclaration>().singleWhere(
      (node) => node.namePart.typeName.lexeme == 'Sync',
    );
    final syncMethods = syncClass.body.members
        .whereType<MethodDeclaration>()
        .toList();
    final memberNames = syncMethods.map((node) => node.name.lexeme).toList();
    expect(memberNames, isNot(contains('foreground')));
    expect(memberNames, isNot(contains('stores')));
    expect(
      syncMethods
          .where((node) => node.isStatic)
          .map((node) => node.name.lexeme),
      isEmpty,
    );
    expect(memberNames.where((name) => name.startsWith('internal')), isEmpty);
    final fieldNames = syncClass.body.members
        .whereType<FieldDeclaration>()
        .expand((node) => node.fields.variables)
        .map((node) => node.name.lexeme)
        .toList();
    expect(fieldNames, isNot(contains('foreground')));
    expect(fieldNames, isNot(contains('stores')));
    expect(fieldNames.where((name) => name.startsWith('internal')), isEmpty);
    final sources = [
      ...Directory('features/coins/lib').listSync(recursive: true),
      ...Directory('packages/labels/lib').listSync(recursive: true),
      File('lib/core_locator.dart'),
      File('lib/locator.dart'),
      File('lib/init.dart'),
      File('test/recoverbull_composition_test.dart'),
    ];
    // These other owners' foreground factories are not runtime loans.
    final allowed = {'WalletHistoryEvents'};
    final access = RegExp(r'(\w+)?\s*\.\s*foreground\b');
    expect([
      for (final file in sources.whereType<File>())
        if (file.path.endsWith('.dart') && !file.path.endsWith('.g.dart'))
          for (final match in access.allMatches(file.readAsStringSync()))
            if (!allowed.contains(match.group(1)))
              '${file.path}: ${match.group(0)}',
    ], isEmpty);
  });

  test('detects both direct and multiline store loans', () {
    expect(
      _loans('''
Future<void> inspect() async {
  final gate = unwrap(await runtime.foreground()).stores.spendGate;
  final input = (foreground as Object)
      .value
      .stores
      .inputReservations;
  // unrelated.stores
}
'''),
      ['foreground()', '.stores', '.stores'],
    );
  });

  test(
    'Ark has no raw foreground loans and Sync does not export its getter',
    () {
      final violations = <String>[];
      for (final file in Directory(
        'features/ark/lib',
      ).listSync(recursive: true)) {
        if (file is! File || !file.path.endsWith('.dart')) continue;
        for (final loan in _loans(file.readAsStringSync())) {
          violations.add('${file.path}: $loan');
        }
      }
      for (final barrel in [
        'packages/sync/lib/sync.dart',
        'packages/sync/lib/setup.dart',
        'packages/sync/lib/protocol.dart',
      ]) {
        final unit = parseString(content: File(barrel).readAsStringSync()).unit;
        for (final export in unit.directives.whereType<ExportDirective>()) {
          final shown = export.combinators.whereType<ShowCombinator>();
          for (final forbidden in [
            'SyncForegroundStores',
            'SyncInternalAccess',
            'WalletInternalAccess',
          ]) {
            final exportsForbidden =
                shown.any(
                  (show) =>
                      show.shownNames.any((name) => name.name == forbidden),
                ) ||
                (export.uri.stringValue == 'src/public/sync.dart' &&
                    shown.isEmpty);
            if (exportsForbidden) {
              violations.add('$barrel: $forbidden');
            }
          }
        }
      }
      expect(violations, isEmpty);
    },
  );
}

List<String> _loans(String source) {
  final visitor = _LoanVisitor();
  parseString(content: source).unit.accept(visitor);
  return visitor.loans;
}

final class _LoanVisitor extends RecursiveAstVisitor<void> {
  final loans = <String>[];

  @override
  void visitPropertyAccess(PropertyAccess node) {
    super.visitPropertyAccess(node);
    if (node.propertyName.name == 'stores') loans.add('.stores');
  }

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    if (node.identifier.name == 'stores') loans.add('.stores');
    super.visitPrefixedIdentifier(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name == 'foreground') loans.add('foreground()');
    super.visitMethodInvocation(node);
  }
}

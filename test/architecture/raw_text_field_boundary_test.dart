import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'workspace_sources.dart';

const _rawFields = {
  'TextField',
  'TextFormField',
  'CupertinoTextField',
  'CupertinoTextFormFieldRow',
  'EditableText',
  'SearchBar',
};

// At most one construction of the named type is allowed at each site.
const _allowed = {
  // This sealed cell is written by the private recovery keyboard, not the IME.
  'features/mnemonic_entry/lib/src/mnemonic_widget.dart': (
    'MnemonicWord',
    'TextField',
  ),
};

enum _Use { construction, alias, inheritance, tearOff }

class _RawFields extends RecursiveAstVisitor<void> {
  final found = <({String type, String? owner, _Use use, int offset})>[];

  void _record(String? type, AstNode node, _Use use) {
    if (type == null || !_rawFields.contains(type)) return;
    final owner = node.thisOrAncestorOfType<ClassDeclaration>();
    found.add((
      type: type,
      owner:
          owner?.namePart.typeName.lexeme ??
          node.thisOrAncestorOfType<FunctionDeclaration>()?.name.lexeme,
      use: use,
      offset: node.offset,
    ));
  }

  String? _targetName(Expression? target) => switch (target) {
    SimpleIdentifier(:final name) => name,
    PrefixedIdentifier(:final identifier) => identifier.name,
    _ => null,
  };

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    _record(node.constructorName.type.name.lexeme, node, .construction);
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    // Without resolution the parser represents bare calls, including aliased
    // imports such as `material.TextField()`, as method invocations.
    final name = node.methodName.name;
    _record(
      _rawFields.contains(name) ? name : _targetName(node.target),
      node,
      .construction,
    );
    super.visitMethodInvocation(node);
  }

  @override
  void visitConstructorReference(ConstructorReference node) {
    _record(node.constructorName.type.name.lexeme, node, .tearOff);
    super.visitConstructorReference(node);
  }

  // Unresolved named constructor tear-offs can also look like property reads.
  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    _record(node.prefix.name, node, .tearOff);
    super.visitPrefixedIdentifier(node);
  }

  @override
  void visitPropertyAccess(PropertyAccess node) {
    _record(_targetName(node.target), node, .tearOff);
    super.visitPropertyAccess(node);
  }

  @override
  void visitNamedType(NamedType node) {
    switch (node.parent) {
      case GenericTypeAlias():
        _record(node.name.lexeme, node, .alias);
      case ExtendsClause() ||
          ImplementsClause() ||
          WithClause() ||
          ClassTypeAlias():
        _record(node.name.lexeme, node, .inheritance);
    }
    super.visitNamedType(node);
  }
}

Iterable<({String type, String? owner, _Use use, int line})> _uses(
  String source,
) {
  final parsed = parseString(content: source, throwIfDiagnostics: false);
  final visitor = _RawFields();
  parsed.unit.accept(visitor);
  return visitor.found.map(
    (hit) => (
      type: hit.type,
      owner: hit.owner,
      use: hit.use,
      line: parsed.lineInfo.getLocation(hit.offset).lineNumber,
    ),
  );
}

Directory _workspaceRoot() {
  var root = Directory.current.absolute;
  while (!File(p.join(root.path, 'WORKSPACE.md')).existsSync()) {
    final parent = root.parent;
    if (root.path == parent.path) throw StateError('Workspace root not found');
    root = parent;
  }
  return root;
}

Iterable<File> _productionDart(Directory root) sync* {
  final members = (readPubspec(root.path)['workspace'] as List).cast<String>();
  for (final relative in [
    '.',
    ...members.where((m) => m != 'packages/bull_ui'),
  ]) {
    final lib = Directory(p.join(root.path, relative, 'lib'));
    if (!lib.existsSync()) continue;
    yield* lib
        .listSync(recursive: true, followLinks: false)
        .whereType<File>()
        .where((file) => p.extension(file.path) == '.dart');
  }
}

void main() {
  test(
    'recognises raw input uses, not comments, strings or type annotations',
    () {
      expect(
        _uses('''
void draw() {
  // TextFormField()
  print('EditableText()');
  const TextField();
  material.TextFormField();
  CupertinoTextField();
  new widgets.EditableText();
}
typedef Field = material.TextField;
final create = TextField.new;
final createPrefixed = widgets.EditableText.new;
final borderless = cupertino.CupertinoTextField.borderless;
class MyField extends material.TextFormField {}
TextField? nullableField;
void search() {
  material.SearchBar();
  const CupertinoTextFormFieldRow();
  const BullSearchBar();
}
'''),
        [
          (type: 'TextField', owner: 'draw', use: _Use.construction, line: 4),
          (
            type: 'TextFormField',
            owner: 'draw',
            use: _Use.construction,
            line: 5,
          ),
          (
            type: 'CupertinoTextField',
            owner: 'draw',
            use: _Use.construction,
            line: 6,
          ),
          (
            type: 'EditableText',
            owner: 'draw',
            use: _Use.construction,
            line: 7,
          ),
          (type: 'TextField', owner: null, use: _Use.alias, line: 9),
          (type: 'TextField', owner: null, use: _Use.tearOff, line: 10),
          (type: 'EditableText', owner: null, use: _Use.tearOff, line: 11),
          (
            type: 'CupertinoTextField',
            owner: null,
            use: _Use.tearOff,
            line: 12,
          ),
          (
            type: 'TextFormField',
            owner: 'MyField',
            use: _Use.inheritance,
            line: 13,
          ),
          (
            type: 'SearchBar',
            owner: 'search',
            use: _Use.construction,
            line: 16,
          ),
          (
            type: 'CupertinoTextFormFieldRow',
            owner: 'search',
            use: _Use.construction,
            line: 17,
          ),
        ],
      );
    },
  );

  test('workspace consumers use text fields through bull_ui', () {
    final root = _workspaceRoot();
    final remaining = Map.of(_allowed);
    final unexpected = <String>[];
    for (final file in _productionDart(root)) {
      final path = p.relative(file.path, from: root.path);
      // Avoid parsing files that cannot contain a relevant use.
      final source = file.readAsStringSync();
      if (!_rawFields.any(source.contains)) continue;
      for (final hit in _uses(source)) {
        if (hit.use == _Use.construction &&
            remaining[path] == (hit.owner, hit.type)) {
          remaining.remove(path);
        } else {
          unexpected.add('$path:${hit.line}: ${hit.type} (${hit.use.name})');
        }
      }
    }
    expect(
      [
        ...unexpected..sort(),
        ...remaining.keys.map((path) => 'Stale exception: $path'),
      ],
      isEmpty,
      reason: 'Use a bull_ui input instead of a raw text field.',
    );
  });
}

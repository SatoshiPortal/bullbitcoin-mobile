// Static enumeration of the app's `go_router` routing table.
//
// The scan is rooted at the repository root and limited to its `lib/` and
// `features/` (see [routeRoots]). Nothing under `packages/` is scanned: a
// package may declare `GoRoute`s of its own, and the atlas must never mistake
// one for an app route.
//
// A runtime walk would have to build `AppRouter.router`, which dereferences
// every feature through `GetIt` at construction time and needs the ~650 lines
// of fakes already carried by `test/features/ark/ark_root_router_test.dart`.
// This scanner instead parses the non-test sources that declare `GoRoute` and
// `ShellRoute` constructors, resolves their `name`/`path` arguments against the
// enums, classes and constants they reference, and expands the collection-for
// loops that generate routes (QR devices, the Ark host, signers, ...).
//
// It deliberately fails instead of guessing: an argument it cannot resolve is
// an error naming the file, the line and the expression, so a new shape of
// route definition cannot slip past the atlas guard unnoticed.
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:path/path.dart' as p;

import 'atlas_paths.dart';

/// Roots scanned for route declarations, relative to the repository root.
///
/// `packages/` and the other roots are deliberately absent: only the app
/// declares routes the atlas describes.
const routeRoots = ['lib', 'features'];

/// One routing-table entry, with the values as written in the constructor.
final class AtlasRouteEntry {
  const AtlasRouteEntry({
    required this.kind,
    required this.name,
    required this.path,
    required this.source,
    this.generatedBy,
  }) : assert(kind == 'route' || kind == 'shell' || kind == 'redirect_only');

  /// `route`, `shell` or `redirect_only`.
  final String kind;

  /// The `name:` argument, resolved; null when the constructor declares none.
  final String? name;

  /// The `path:` argument, resolved, as written in the constructor. Nested
  /// routes declare a relative segment (`backup-settings`); the manifest stores
  /// the full path and the guard compares the suffix.
  final String? path;

  /// `file:line` of the constructor.
  final String source;

  /// Which collection-for generates this entry, when it is loop-generated.
  final String? generatedBy;

  /// Identity used to compare the code and the manifest: two constructors that
  /// declare the same name and path (a route reused by two builders, or the Ark
  /// host and the feature it dispatches to) are the same table entry.
  String get identity => '${name ?? ''}\u0000${path ?? ''}';

  @override
  String toString() => '$kind ${name ?? '-'} ${path ?? '-'} ($source)';
}

/// Thrown when a route argument cannot be resolved statically.
final class AtlasRouteException implements Exception {
  AtlasRouteException(this.message);
  final String message;

  @override
  String toString() => 'AtlasRouteException: $message';
}

/// Scans [routeRoots] under [rootDirectory] and returns every routing-table
/// entry, sorted by source then path. Throws [AtlasRouteException] when an
/// argument cannot be resolved.
///
/// [rootDirectory] defaults to [atlasRepositoryRoot]; every source path in the
/// result is relative to it, so the same scan answers identically whether it
/// runs from the repository root or from this package.
List<AtlasRouteEntry> scanRouteTable({String? rootDirectory}) {
  final scanner = _Scanner(rootDirectory ?? atlasRepositoryRoot);
  return scanner.scan();
}

// ---------------------------------------------------------------------------
// Source model

final class _Unit {
  _Unit(this.path, this.unit);
  final String path;
  final CompilationUnit unit;
}

final class _EnumInfo {
  _EnumInfo(
    this.name,
    this.file,
    this.constants,
    this.fields,
    this.argumentIndex,
  );
  final String name;
  final String file;

  /// Constant name -> positional argument expressions.
  final Map<String, List<Expression>> constants;

  /// Declared instance field names, in declaration order.
  final List<String> fields;

  /// Field name -> position of the constructor parameter that fills it.
  ///
  /// Built from the enum's own constant constructor, so a field declared in a
  /// different order from the constructor parameters is still read correctly
  /// and a field the constructor does not fill is not read at all.
  final Map<String, int> argumentIndex;
}

final class _EnumValue {
  _EnumValue(this.info, this.constant);
  final _EnumInfo info;
  final String constant;
}

/// A `field: value` pair produced by `someMap.entries`.
final class _PairValue {
  _PairValue(this.key, this.value);
  final _Value key;
  final _Value value;
}

/// The value a loop variable is bound to.
sealed class _Value {
  const _Value();
}

final class _StringValue extends _Value {
  const _StringValue(this.value);
  final String value;
}

final class _EnumConstantValue extends _Value {
  const _EnumConstantValue(this.value);
  final _EnumValue value;
}

final class _PairEntryValue extends _Value {
  const _PairEntryValue(this.value);
  final _PairValue value;
}

/// A record literal, bound to a record pattern such as
/// `for (final (route, action) in [...])`.
final class _RecordValue extends _Value {
  const _RecordValue(this.fields);
  final List<Expression> fields;
}

/// A record field bound to a loop variable: resolved only when the route
/// argument actually reads it, so unrelated fields (a builder action, say) are
/// never resolved.
final class _DeferredValue extends _Value {
  const _DeferredValue(this.expression);
  final Expression expression;
}

final class _Binding {
  const _Binding(this.value);
  final _Value value;
}

typedef _Env = Map<String, _Binding>;

final class _Loop {
  const _Loop(this.names, this.iterable);
  final List<String> names;
  final Expression iterable;
}

// ---------------------------------------------------------------------------

final class _Scanner {
  _Scanner(this.rootDirectory);

  final String rootDirectory;
  final List<_Unit> _units = [];

  // Indexes built once for the whole scan.
  final Map<String, List<_EnumInfo>> _enums = {};
  final Set<String> _typeNames = {};
  final Map<String, Map<String, Expression>> _topLevelConstants = {};
  final Map<String, List<Map<String, Expression>>> _classConstants = {};
  final Map<String, List<(String, Expression)>> _globalTopLevelConstants = {};
  final Map<String, _Unit> _unitsByPath = {};

  List<AtlasRouteEntry> scan() {
    _collectUnits();
    _unitsByPath.addAll({for (final unit in _units) unit.path: unit});
    _buildIndexes();
    final entries = <AtlasRouteEntry>[];
    for (final unit in _units) {
      unit.unit.accept(_RouteVisitor(this, unit, entries));
    }
    entries.sort((a, b) {
      final bySource = a.source.compareTo(b.source);
      if (bySource != 0) return bySource;
      return (a.path ?? '').compareTo(b.path ?? '');
    });
    return entries;
  }

  void _collectUnits() {
    for (final root in routeRoots) {
      final directory = Directory(p.join(rootDirectory, root));
      if (!directory.existsSync()) continue;
      for (final entity in directory.listSync(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is! File) continue;
        final path = p.normalize(entity.path);
        if (!path.endsWith('.dart') || _isSkipped(path)) continue;
        final unit = parseString(
          content: entity.readAsStringSync(),
          path: path,
          throwIfDiagnostics: false,
        ).unit;
        _units.add(_Unit(_relative(path), unit));
      }
    }
    _units.sort((a, b) => a.path.compareTo(b.path));
  }

  bool _isSkipped(String path) {
    final segments = p.split(path);
    if (segments.contains('test') ||
        segments.contains('integration_test') ||
        segments.contains('build') ||
        segments.contains('generated') ||
        segments.contains('.dart_tool')) {
      return true;
    }
    return path.endsWith('.g.dart') ||
        path.endsWith('.freezed.dart') ||
        path.endsWith('.drift.dart') ||
        path.endsWith('.gr.dart') ||
        path.endsWith('.config.dart') ||
        path.endsWith('.mocks.dart');
  }

  String _relative(String path) =>
      p.posix.joinAll(p.split(p.relative(path, from: rootDirectory)));

  void _buildIndexes() {
    for (final unit in _units) {
      final topLevel = <String, Expression>{};
      _topLevelConstants[unit.path] = topLevel;
      for (final declaration in unit.unit.declarations) {
        if (declaration is TopLevelVariableDeclaration) {
          for (final variable in declaration.variables.variables) {
            final initializer = variable.initializer;
            if (initializer != null) {
              topLevel[variable.name.lexeme] = initializer;
              (_globalTopLevelConstants[variable.name.lexeme] ??= []).add((
                unit.path,
                initializer,
              ));
            }
          }
        }
        if (declaration is EnumDeclaration) {
          _registerEnum(unit.path, declaration);
        }
        if (declaration is ClassDeclaration) {
          final name = declaration.namePart.typeName.lexeme;
          _registerType(name);
          _registerClassConstants(name, declaration);
        }
        if (declaration is MixinDeclaration) {
          _registerType(declaration.name.lexeme);
        }
      }
    }
  }

  void _registerType(String name) => _typeNames.add(name);

  void _registerClassConstants(String className, ClassDeclaration declaration) {
    final constants = <String, Expression>{};
    for (final member in declaration.body.members) {
      if (member is! FieldDeclaration || !member.isStatic) continue;
      for (final variable in member.fields.variables) {
        final initializer = variable.initializer;
        if (initializer != null) constants[variable.name.lexeme] = initializer;
      }
    }
    final candidates = _classConstants[className] ??= [];
    if (constants.isNotEmpty) candidates.add(constants);
  }

  void _registerEnum(String file, EnumDeclaration declaration) {
    final name = declaration.namePart.typeName.lexeme;
    _registerType(name);
    final constants = <String, List<Expression>>{};
    for (final constant in declaration.body.constants) {
      final argumentList = constant.arguments?.argumentList;
      constants[constant.name.lexeme] = argumentList == null
          ? const []
          : argumentList.arguments.whereType<Expression>().toList();
    }
    final fields = <String>[];
    for (final member in declaration.body.members) {
      if (member is FieldDeclaration && !member.isStatic) {
        for (final variable in member.fields.variables) {
          fields.add(variable.name.lexeme);
        }
      }
    }
    final argumentIndex = <String, int>{};
    for (final member in declaration.body.members) {
      if (member is! ConstructorDeclaration) continue;
      if (member.factoryKeyword != null) continue;
      final parameters = member.parameters.parameters;
      if (parameters.any((parameter) => parameter.isNamed)) break;
      for (final (index, parameter) in parameters.indexed) {
        if (parameter is FieldFormalParameter) {
          argumentIndex[parameter.name.lexeme] = index;
        }
      }
      break;
    }
    final candidates = _enums[name] ??= [];
    candidates.add(_EnumInfo(name, file, constants, fields, argumentIndex));
  }

  // -------------------------------------------------------------------------
  // Resolution

  String _resolveString(
    Expression expression,
    _Env env,
    _Unit unit,
    String context,
  ) {
    final value = _resolve(expression, env, unit, context);
    if (value is _StringValue) return value.value;
    throw AtlasRouteException(
      '$context: ${expression.toSource()} is not a string literal the atlas '
      'resolver understands',
    );
  }

  _Value _force(_Value value, _Unit unit, String context) {
    if (value is _DeferredValue) {
      return _resolve(value.expression, const {}, unit, context);
    }
    return value;
  }

  _Value _resolve(Expression expression, _Env env, _Unit unit, String context) {
    switch (expression) {
      case SimpleStringLiteral(:final value):
        return _StringValue(value);
      case AdjacentStrings(:final strings):
        final buffer = StringBuffer();
        for (final string in strings) {
          final value = _resolve(string, env, unit, context);
          if (value is! _StringValue) break;
          buffer.write(value.value);
        }
        return _StringValue(buffer.toString());
      case StringInterpolation(:final elements):
        final buffer = StringBuffer();
        for (final element in elements) {
          if (element is InterpolationString) {
            buffer.write(element.value);
            continue;
          }
          if (element is InterpolationExpression) {
            final value = _resolve(element.expression, env, unit, context);
            if (value is _StringValue) {
              buffer.write(value.value);
              continue;
            }
          }
          throw AtlasRouteException(
            '$context: interpolation ${expression.toSource()} is not fully '
            'resolvable',
          );
        }
        return _StringValue(buffer.toString());
      case ParenthesizedExpression(:final expression):
        return _resolve(expression, env, unit, context);
      case RecordLiteral(:final fields):
        return _RecordValue([
          for (final field in fields) field.fieldExpression,
        ]);
      case SimpleIdentifier():
        return _resolveIdentifier(expression, env, unit, context);
      case PrefixedIdentifier():
        return _resolvePrefixed(expression, env, unit, context);
      case PropertyAccess():
        return _resolveProperty(expression, env, unit, context);
      case IndexExpression():
        throw AtlasRouteException(
          '$context: index expression ${expression.toSource()} is not '
          'supported by the atlas resolver',
        );
      default:
        throw AtlasRouteException(
          '$context: cannot resolve ${expression.toSource()}',
        );
    }
  }

  _Value _resolveIdentifier(
    SimpleIdentifier identifier,
    _Env env,
    _Unit unit,
    String context,
  ) {
    final bound = env[identifier.name];
    if (bound != null) return _force(bound.value, unit, context);

    final shadowing = _shadowedLocal(identifier);
    if (shadowing != null) {
      throw AtlasRouteException(
        '$context: ${identifier.name} is a $shadowing in scope, and the atlas '
        'resolver reads sources without running them. Pass a literal or a '
        'constant to the route constructor.',
      );
    }

    final enclosing = _enclosingClass(identifier);
    if (enclosing != null) {
      final constant = _classConstant(
        enclosing.namePart.typeName.lexeme,
        identifier.name,
        unit,
        context,
      );
      if (constant != null) return _resolve(constant, env, unit, context);
    }

    final topLevel = _topLevelConstants[unit.path]?[identifier.name];
    if (topLevel != null) return _resolve(topLevel, env, unit, context);

    final imported = _globalTopLevelConstants[identifier.name];
    if (imported != null) {
      if (imported.length != 1) {
        throw AtlasRouteException(
          '$context: ${identifier.name} is declared in several libraries: '
          '${imported.map((candidate) => candidate.$1).join(', ')}',
        );
      }
      final (ownerPath, initializer) = imported.single;
      final owner = _unitsByPath[ownerPath];
      if (owner == null) {
        throw AtlasRouteException(
          '$context: ${identifier.name} is declared in $ownerPath, which is '
          'outside the scanned roots',
        );
      }
      return _resolve(initializer, const {}, owner, context);
    }

    if (_typeNames.contains(identifier.name)) {
      throw AtlasRouteException(
        '$context: ${identifier.name} names a type, not a value',
      );
    }
    throw AtlasRouteException(
      '$context: cannot resolve identifier ${identifier.name} '
      '(unindexed constant?)',
    );
  }

  /// Describes the parameter or local variable that shadows [identifier].
  ///
  /// The resolver reads sources without running them, so it cannot know the
  /// value of a parameter or of a variable declared in an enclosing body.
  /// Naming it keeps the resolver from falling back to an unrelated top-level
  /// constant that happens to share the name.
  String? _shadowedLocal(SimpleIdentifier identifier) {
    final name = identifier.name;
    AstNode child = identifier;
    for (
      AstNode? current = identifier.parent;
      current != null;
      current = current.parent
    ) {
      if (current is Block && _blockDeclaresBefore(current, name, child)) {
        return 'local variable';
      }
      if (current is ForStatement &&
          _forPartsDeclare(current.forLoopParts, name)) {
        return 'loop variable';
      }
      if (current is CatchClause && _catchDeclares(current, name)) {
        return 'catch parameter';
      }
      final parameters = switch (current) {
        FunctionExpression(:final parameters) => parameters,
        MethodDeclaration(:final parameters) => parameters,
        ConstructorDeclaration(:final parameters) => parameters,
        _ => null,
      };
      if (parameters != null && _parametersDeclare(parameters, name)) {
        return 'function parameter';
      }
      child = current;
    }
    return null;
  }

  bool _blockDeclaresBefore(Block block, String name, AstNode reference) {
    for (final statement in block.statements) {
      if (identical(statement, reference)) return false;
      if (statement is! VariableDeclarationStatement) continue;
      for (final variable in statement.variables.variables) {
        if (variable.name.lexeme == name) return true;
      }
    }
    return false;
  }

  bool _forPartsDeclare(ForLoopParts parts, String name) {
    if (parts is ForPartsWithDeclarations) {
      return parts.variables.variables.any(
        (variable) => variable.name.lexeme == name,
      );
    }
    if (parts is ForEachPartsWithDeclaration) {
      return parts.loopVariable.name.lexeme == name;
    }
    if (parts is ForEachPartsWithIdentifier) {
      return parts.identifier.name == name;
    }
    return false;
  }

  bool _catchDeclares(CatchClause clause, String name) {
    final exception = clause.exceptionParameter;
    if (exception != null && exception.name.lexeme == name) return true;
    final stackTrace = clause.stackTraceParameter;
    return stackTrace != null && stackTrace.name.lexeme == name;
  }

  bool _parametersDeclare(FormalParameterList parameters, String name) {
    for (final parameter in parameters.parameters) {
      if (_parameterName(parameter) == name) return true;
    }
    return false;
  }

  String? _parameterName(FormalParameter parameter) => parameter.name?.lexeme;

  _Value _resolvePrefixed(
    PrefixedIdentifier expression,
    _Env env,
    _Unit unit,
    String context,
  ) {
    final prefix = expression.prefix.name;
    final member = expression.identifier.name;

    final bound = env[prefix];
    if (bound != null) {
      final pair = _force(bound.value, unit, context);
      if (pair is _PairEntryValue) {
        if (member == 'key') return pair.value.key;
        if (member == 'value') return pair.value.value;
      }
      if (pair is _EnumConstantValue) {
        return _enumMember(pair.value, member, env, unit, context);
      }
    }

    final enumInfo = _enumContaining(prefix, member, unit.path);
    if (enumInfo != null) {
      if (member == 'values') {
        throw AtlasRouteException(
          '$context: ${expression.toSource()} is only valid as a loop '
          'iterable',
        );
      }
      return _EnumConstantValue(_EnumValue(enumInfo, member));
    }

    final constant = _classConstant(prefix, member, unit, context);
    if (constant != null) return _resolve(constant, env, unit, context);

    if (_typeNames.contains(prefix)) {
      throw AtlasRouteException(
        '$context: $prefix.$member is not a static constant the atlas '
        'resolver can read',
      );
    }

    throw AtlasRouteException(
      '$context: cannot resolve ${expression.toSource()} '
      '(unknown type or import prefix $prefix)',
    );
  }

  /// The enum named [typeName] that declares [constant], preferring a
  /// declaration in [file] when several private types share the name.
  _EnumInfo? _enumContaining(String typeName, String constant, String file) {
    final candidates = _enums[typeName];
    if (candidates == null) return null;
    final matching = [
      for (final candidate in candidates)
        if (candidate.constants.containsKey(constant)) candidate,
    ];
    if (matching.isEmpty) return null;
    return _prefer(matching, file, (candidate) => candidate.file) ??
        (matching.length == 1
            ? matching.single
            : throw AtlasRouteException(
                'enum $typeName.$constant is declared in several libraries: '
                '${matching.map((candidate) => candidate.file).join(', ')}',
              ));
  }

  /// The static constant [member] of the class [typeName], preferring a
  /// declaration in [file] when several private types share the name.
  Expression? _classConstant(
    String typeName,
    String member,
    _Unit unit,
    String context,
  ) {
    final candidates = _classConstants[typeName];
    if (candidates == null) return null;
    final matching = [
      for (final candidate in candidates)
        if (candidate.containsKey(member)) candidate,
    ];
    if (matching.isEmpty) return null;
    if (matching.length == 1) return matching.single[member];
    throw AtlasRouteException(
      '$context: $typeName.$member matches several static constants; the '
      'atlas resolver cannot tell them apart',
    );
  }

  T? _prefer<T>(List<T> candidates, String file, String Function(T) owner) {
    for (final candidate in candidates) {
      if (owner(candidate) == file) return candidate;
    }
    return null;
  }

  _Value _resolveProperty(
    PropertyAccess expression,
    _Env env,
    _Unit unit,
    String context,
  ) {
    final target = expression.target;
    final property = expression.propertyName.name;
    if (target == null) {
      throw AtlasRouteException(
        '$context: cannot resolve implicit .$property access',
      );
    }
    final resolved = _resolve(target, env, unit, context);
    if (resolved is _EnumConstantValue) {
      return _enumMember(resolved.value, property, env, unit, context);
    }
    if (resolved is _PairEntryValue) {
      if (property == 'key') return resolved.value.key;
      if (property == 'value') return resolved.value.value;
    }
    throw AtlasRouteException(
      '$context: cannot read .$property on ${target.toSource()}',
    );
  }

  _Value _enumMember(
    _EnumValue value,
    String member,
    _Env env,
    _Unit unit,
    String context,
  ) {
    if (member == 'name') return _StringValue(value.constant);
    if (!value.info.fields.contains(member)) {
      throw AtlasRouteException(
        '$context: ${value.info.name}.$member is not a declared field',
      );
    }
    final index = value.info.argumentIndex[member];
    if (index == null) {
      throw AtlasRouteException(
        '$context: ${value.info.name}.$member is not filled by a positional '
        '`this.$member` constructor parameter, so the atlas resolver cannot '
        'tell which constant argument holds it',
      );
    }
    final arguments = value.info.constants[value.constant] ?? const [];
    if (index >= arguments.length) {
      throw AtlasRouteException(
        '$context: ${value.info.name}.${value.constant} has no argument for '
        '$member',
      );
    }
    return _resolve(arguments[index], env, unit, context);
  }

  ClassDeclaration? _enclosingClass(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is ClassDeclaration) return current;
      if (current is CompilationUnit) return null;
      current = current.parent;
    }
    return null;
  }

  /// Enumerates the values a collection-for iterates over, with their binding
  /// names. Returns an empty list when the iterable is not statically known.
  List<_Env> _bindings(_Loop loop, _Env env, _Unit unit, String context) {
    final iterable = _resolveIterable(loop.iterable, env, unit, context);
    final bindings = <_Env>[];
    for (final value in iterable) {
      final binding = _bind(loop.names, value, loop.iterable, unit, context);
      if (binding == null) continue;
      bindings.add({...env, ...binding});
    }
    return bindings;
  }

  Map<String, _Binding>? _bind(
    List<String> names,
    _Value value,
    Expression iterable,
    _Unit unit,
    String context,
  ) {
    if (names.length == 1) {
      return {names.single: _Binding(value)};
    }
    if (value is _RecordValue && value.fields.length == names.length) {
      return {
        for (var i = 0; i < names.length; i++)
          names[i]: _Binding(_DeferredValue(value.fields[i])),
      };
    }
    throw AtlasRouteException(
      '$context: cannot bind ${names.join(', ')} to the elements of '
      '${iterable.toSource()}',
    );
  }

  _Value _resolveExpressionValue(
    Expression expression,
    _Unit unit,
    String context,
  ) {
    return _resolve(expression, const {}, unit, context);
  }

  List<_Value> _resolveIterable(
    Expression expression,
    _Env env,
    _Unit unit,
    String context,
  ) {
    final iterable = _stripParens(expression);

    // `SomeEnum.values` parses as a PrefixedIdentifier; `a.b.values` as a
    // PropertyAccess. `someMap.entries` has the same two shapes.
    String? typeName;
    String? member;
    Expression? targetExpression;
    if (iterable is PrefixedIdentifier) {
      typeName = iterable.prefix.name;
      member = iterable.identifier.name;
    } else if (iterable is PropertyAccess) {
      final target = iterable.target;
      if (target == null) {
        throw AtlasRouteException(
          '$context: cannot resolve implicit ${iterable.toSource()}',
        );
      }
      targetExpression = _stripParens(target);
      member = iterable.propertyName.name;
      if (targetExpression is PrefixedIdentifier) {
        typeName = targetExpression.prefix.name;
        member = targetExpression.identifier.name == 'values'
            ? 'values'
            : member;
      }
    }

    if (member == 'values' && typeName != null) {
      final candidates = _enums[typeName];
      if (candidates != null) {
        final info =
            _prefer(candidates, unit.path, (c) => c.file) ??
            (candidates.length == 1
                ? candidates.single
                : throw AtlasRouteException(
                    '$context: enum $typeName is declared in several libraries',
                  ));
        return [
          for (final constant in info.constants.keys)
            _EnumConstantValue(_EnumValue(info, constant)),
        ];
      }
    }

    if (member == 'entries') {
      final Expression? owner;
      if (targetExpression != null) {
        owner = targetExpression;
      } else if (iterable is PrefixedIdentifier) {
        owner = _topLevelConstants[unit.path]?[iterable.prefix.name];
      } else {
        owner = null;
      }
      if (owner != null) {
        final map = _resolveMapLiteral(owner, env, unit, context);
        return [
          for (final element in map.elements)
            if (element is MapLiteralEntry)
              _PairEntryValue(
                _PairValue(
                  _resolveExpressionValue(element.key, unit, context),
                  _resolveExpressionValue(element.value, unit, context),
                ),
              ),
        ];
      }
    }

    final list = _resolveListLiteral(iterable, env, unit, context);
    if (list != null) {
      return [
        for (final element in list.elements)
          if (element is Expression)
            _resolveExpressionValue(element, unit, context),
      ];
    }

    throw AtlasRouteException(
      '$context: cannot enumerate ${expression.toSource()} for route '
      'expansion',
    );
  }

  ListLiteral? _resolveListLiteral(
    Expression expression,
    _Env env,
    _Unit unit,
    String context,
  ) {
    final value = _stripParens(expression);
    if (value is ListLiteral) return value;
    if (value is SimpleIdentifier) {
      final topLevel = _topLevelConstants[unit.path]?[value.name];
      if (topLevel != null) {
        final resolved = _stripParens(topLevel);
        if (resolved is ListLiteral) return resolved;
        if (resolved is SimpleIdentifier) {
          return _resolveListLiteral(resolved, env, unit, context);
        }
      }
    }
    return null;
  }

  SetOrMapLiteral _resolveMapLiteral(
    Expression expression,
    _Env env,
    _Unit unit,
    String context,
  ) {
    final value = _stripParens(expression);
    if (value is SetOrMapLiteral && _isMap(value)) return value;
    if (value is SimpleIdentifier) {
      final topLevel = _topLevelConstants[unit.path]?[value.name];
      if (topLevel != null) {
        final resolved = _stripParens(topLevel);
        if (resolved is SetOrMapLiteral && _isMap(resolved)) return resolved;
      }
    }
    throw AtlasRouteException(
      '$context: cannot resolve the map ${expression.toSource()}',
    );
  }

  bool _isMap(SetOrMapLiteral literal) =>
      literal.elements.any((element) => element is MapLiteralEntry);

  Expression _stripParens(Expression expression) {
    var current = expression;
    while (current is ParenthesizedExpression) {
      current = current.expression;
    }
    return current;
  }

  String _source(_Unit unit, AstNode node) {
    final line = unit.unit.lineInfo.getLocation(node.offset).lineNumber;
    return '${unit.path}:$line';
  }

  String _loopDescription(_Loop loop) {
    final names = loop.names.isEmpty ? 'value' : loop.names.join(', ');
    return 'for ($names in ${loop.iterable.toSource()})';
  }

  /// Enclosing collection/statement for-loops, outermost first.
  List<_Loop> _loopsOf(AstNode node) {
    final loops = <_Loop>[];
    AstNode? current = node.parent;
    while (current != null) {
      if (current is ForElement) {
        final parts = current.forLoopParts;
        final loop = _loopFromParts(parts);
        if (loop != null) loops.add(loop);
      } else if (current is ForStatement) {
        final loop = _loopFromParts(current.forLoopParts);
        if (loop != null) loops.add(loop);
      } else if (current is CompilationUnit) {
        break;
      }
      current = current.parent;
    }
    return loops.reversed.toList(growable: false);
  }

  _Loop? _loopFromParts(ForLoopParts parts) {
    if (parts is ForEachPartsWithDeclaration) {
      return _Loop([parts.loopVariable.name.lexeme], parts.iterable);
    }
    if (parts is ForEachPartsWithPattern) {
      final names = <String>[];
      _collectPatternNames(parts.pattern, names);
      return _Loop(names, parts.iterable);
    }
    if (parts is ForEachPartsWithIdentifier) {
      return _Loop([parts.identifier.name], parts.iterable);
    }
    return null;
  }

  void _collectPatternNames(DartPattern pattern, List<String> names) {
    switch (pattern) {
      case DeclaredVariablePattern(:final name):
        names.add(name.lexeme);
      case RecordPattern(:final fields):
        for (final field in fields) {
          _collectPatternNames(field.pattern, names);
        }
      case ParenthesizedPattern(:final pattern):
        _collectPatternNames(pattern, names);
      default:
        break;
    }
  }

  /// Expands the loops enclosing [node] into the bindings of each constructed
  /// route instance.
  List<_Env> _expand(AstNode node, _Unit unit, String context) {
    final loops = _loopsOf(node);
    var envs = <_Env>[const {}];
    for (final loop in loops) {
      final next = <_Env>[];
      for (final env in envs) {
        next.addAll(_bindings(loop, env, unit, context));
      }
      envs = next;
    }
    return envs;
  }

  void add(
    AstNode node,
    _Unit unit,
    String kind,
    ArgumentList arguments,
    List<AtlasRouteEntry> entries,
  ) {
    final source = _source(unit, node);
    final named = <String, Expression>{
      for (final argument in arguments.arguments.whereType<NamedArgument>())
        argument.name.lexeme: argument.argumentExpression,
    };
    final loops = _loopsOf(node);
    final envs = _expand(node, unit, source);
    final generatedBy = loops.isEmpty
        ? null
        : loops.map(_loopDescription).join(' nested in ');
    for (final env in envs) {
      final pathExpression = named['path'];
      final nameExpression = named['name'];
      final path = pathExpression == null
          ? null
          : _resolveString(pathExpression, env, unit, source);
      final name = nameExpression == null
          ? null
          : _resolveString(nameExpression, env, unit, source);
      final hasBuilder =
          named.containsKey('builder') || named.containsKey('pageBuilder');
      final routeKind = kind == 'shell'
          ? 'shell'
          : hasBuilder
          ? 'route'
          : 'redirect_only';
      entries.add(
        AtlasRouteEntry(
          kind: routeKind,
          name: name,
          path: path,
          source: source,
          generatedBy: generatedBy,
        ),
      );
    }
  }
}

final class _RouteVisitor extends RecursiveAstVisitor<Object?> {
  _RouteVisitor(this.scanner, this.unit, this.entries);

  final _Scanner scanner;
  final _Unit unit;
  final List<AtlasRouteEntry> entries;

  @override
  Object? visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName.name;
    if (node.target == null && (name == 'GoRoute' || name == 'ShellRoute')) {
      scanner.add(
        node,
        unit,
        name == 'GoRoute' ? 'route' : 'shell',
        node.argumentList,
        entries,
      );
    }
    return super.visitMethodInvocation(node);
  }

  @override
  Object? visitInstanceCreationExpression(InstanceCreationExpression node) {
    final name = node.constructorName.type.name.lexeme;
    if (name == 'GoRoute' || name == 'ShellRoute') {
      scanner.add(
        node,
        unit,
        name == 'GoRoute' ? 'route' : 'shell',
        node.argumentList,
        entries,
      );
    }
    return super.visitInstanceCreationExpression(node);
  }
}

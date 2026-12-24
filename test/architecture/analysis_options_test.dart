import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'workspace_sources.dart';

const _optionsFile = 'analysis_options.yaml';
const _criticalErrors = {
  'implementation_imports',
  'invalid_use_of_internal_member',
};

Iterable<String> _weakenedOptions(
  YamlMap options, {
  required bool inheritsRoot,
}) sync* {
  final analyzer = options['analyzer'];
  final errors = analyzer is YamlMap ? analyzer['errors'] : null;
  for (final name in _criticalErrors) {
    if (errors is YamlMap && errors.containsKey(name)) {
      if (errors[name] != 'error') yield 'analyzer.errors.$name must be error';
    } else if (!inheritsRoot) {
      yield 'analyzer.errors.$name must be inherited or set to error';
    }
  }

  final linter = options['linter'];
  final rules = linter is YamlMap ? linter['rules'] : null;
  const lint = 'implementation_imports';
  final enabled = switch (rules) {
    YamlMap() when rules.containsKey(lint) => rules[lint] == true,
    YamlList() when rules.contains(lint) => true,
    _ => inheritsRoot,
  };
  if (!enabled) yield 'linter.rules.$lint must be enabled';
}

// Lists of includes are merged in order. Requiring the root last keeps
// optional lint bundles (e.g. flutter_lints) from weakening its guard.
bool _inheritsRoot(YamlMap options, String directory) {
  final include = options['include'];
  final last = include is YamlList ? include.lastOrNull : include;
  return last is String && p.normalize(p.join(directory, last)) == _optionsFile;
}

File _nearestOptions(String directory) {
  var current = p.normalize(directory);
  while (true) {
    final file = File(p.normalize(p.join(current, _optionsFile)));
    if (current == '.' || file.existsSync()) return file;
    current = p.dirname(current);
  }
}

void main() {
  test('workspace members enforce the root analyzer boundary errors', () {
    final members = workspaceMembers();
    expect(members, isNotEmpty);
    final violations = <String>[];
    final files = {
      for (final directory in ['.', ...members.values])
        _nearestOptions(directory).path,
    };
    for (final path in files) {
      final file = File(path);
      final options = loadYaml(file.readAsStringSync()) as YamlMap;
      for (final error in _weakenedOptions(
        options,
        inheritsRoot:
            path != _optionsFile && _inheritsRoot(options, p.dirname(path)),
      )) {
        violations.add('${file.path}: $error');
      }
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('an include does not excuse a local downgrade or disabled lint', () {
    final options = loadYaml('''
include:
  - package:flutter_lints/flutter.yaml
  - ../../../analysis_options.yaml
analyzer:
  errors:
    implementation_imports: warning
    invalid_use_of_internal_member: ignore
linter:
  rules:
    implementation_imports: false
''') as YamlMap;
    expect(_inheritsRoot(options, 'features/owner/pages'), isTrue);
    expect(_weakenedOptions(options, inheritsRoot: true), hasLength(3));
  });

  test('recognizes equivalent explicit configuration without an include', () {
    final options = loadYaml('''
analyzer:
  errors:
    implementation_imports: error
    invalid_use_of_internal_member: error
linter:
  rules:
    - implementation_imports
''') as YamlMap;
    expect(_weakenedOptions(options, inheritsRoot: false), isEmpty);
  });
}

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

// Exclusions are a reviewed allowlist, not a blacklist of broad glob syntax:
// a new glob must not silently make a handwritten source invisible.
const _memberExcludes = {
  'build/**',
  'lib/generated/**',
  '**/*.g.dart',
  '**/*.freezed.dart',
  '**/*.drift.dart',
};
const _scopedExcludes = {
  _optionsFile: {
    'android/**',
    'ios/**',
    'linux/**',
    'tools/app_icons/**',
    'tools/docs_site/**',
    'features/**/lib/generated/**',
    'packages/notifications/lib/generated/**',
    'lib/**/*.g.dart',
    'lib/**/*.freezed.dart',
    'pubspec.yaml',
  },
  'packages/atlas/analysis_options.yaml': {'linux/**', 'web/**'},
  'packages/bull_tor/analysis_options.yaml': {'ios/**'},
  'packages/bull_ui_catalogue/analysis_options.yaml': {'web/**'},
  'packages/onion/analysis_options.yaml': {
    'lib/src/rust/',
    'android/**',
    'ios/**',
  },
};

Iterable<String> _weakenedOptions(
  YamlMap options, {
  required bool inheritsRoot,
  String path = _optionsFile,
}) sync* {
  final analyzer = options['analyzer'];
  final excludes = analyzer is YamlMap ? analyzer['exclude'] : null;
  if (excludes != null) {
    if (excludes is! YamlList) {
      yield 'analyzer.exclude must be a list of reviewed patterns';
    } else {
      for (final pattern in excludes) {
        if (!_memberExcludes.contains(pattern) &&
            !(_scopedExcludes[path]?.contains(pattern) ?? false)) {
          yield 'analyzer.exclude pattern is not reviewed: $pattern';
        }
      }
    }
  }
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

Iterable<String> _nestedOptions(String root) sync* {
  Iterable<String> scan(Directory directory) sync* {
    if (!directory.existsSync()) return;
    for (final entry in directory.listSync(followLinks: false)) {
      final name = p.basename(entry.path);
      if (entry is File && name == _optionsFile) {
        yield p.relative(entry.path, from: root);
      } else if (entry is Directory &&
          name != '.dart_tool' &&
          name != 'build' &&
          !(name == 'fixtures' &&
              p.split(p.relative(entry.path, from: root)).contains('test'))) {
        yield* scan(entry);
      }
    }
  }

  for (final path in ['lib', 'packages', 'features']) {
    yield* scan(Directory(p.join(root, path)));
  }
}

Iterable<String> _optionViolations(String root, Iterable<String> paths) sync* {
  for (final path in paths) {
    final file = File(p.join(root, path));
    final options = loadYaml(file.readAsStringSync()) as YamlMap;
    for (final error in _weakenedOptions(
      options,
      path: path,
      inheritsRoot:
          path != _optionsFile && _inheritsRoot(options, p.dirname(path)),
    )) {
      yield '$path: $error';
    }
  }
}

void main() {
  test('workspace members enforce the root analyzer boundary errors', () {
    final members = workspaceMembers();
    expect(members, isNotEmpty);
    final files = {
      for (final directory in ['.', ...members.values])
        _nearestOptions(directory).path,
      ..._nestedOptions('.'),
    };
    final violations = _optionViolations('.', files.toList()..sort()).toList();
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

  test('rejects arbitrary source exclusions, even in inheriting options', () {
    final options = loadYaml('''
analyzer:
  exclude:
    - build/**
    - lib/generated/**
    - "**/*.g.dart"
    - lib/**
    - lib/src/**
    - src/**
    - "**/*.dart"
    - "*"
    - lib/src/rust/
''') as YamlMap;
    expect(
      _weakenedOptions(
        options,
        inheritsRoot: true,
        path: 'packages/owner/analysis_options.yaml',
      ),
      [
        for (final pattern in [
          'lib/**',
          'lib/src/**',
          'src/**',
          '**/*.dart',
          '*',
          'lib/src/rust/',
        ])
          'analyzer.exclude pattern is not reviewed: $pattern',
      ],
    );
  });

  test('checks nested options but ignores build and test fixtures', () {
    final root = Directory.systemTemp.createTempSync('analysis-options-');
    addTearDown(() => root.deleteSync(recursive: true));
    const nested = 'packages/owner/lib/src/analysis_options.yaml';
    for (final path in [
      nested,
      'packages/owner/.dart_tool/analysis_options.yaml',
      'features/owner/build/lib/analysis_options.yaml',
      'features/owner/test/architecture/fixtures/lib/analysis_options.yaml',
    ]) {
      File(p.join(root.path, path))
        ..createSync(recursive: true)
        ..writeAsStringSync('''
include: ../../../../analysis_options.yaml
analyzer:
  errors:
    implementation_imports: warning
''');
    }
    expect(_nestedOptions(root.path), [nested]);
    expect(_optionViolations(root.path, [nested]), [
      '$nested: analyzer.errors.implementation_imports must be error',
    ]);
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

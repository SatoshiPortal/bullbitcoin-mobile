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
const _standardIncludes = {
  'package:lints/recommended.yaml',
  'package:flutter_lints/flutter.yaml',
};
// Separate Dart projects with their own pubspec and no workspace imports.
const _standaloneTools = {
  'tools/app_icons/analysis_options.yaml',
  'tools/docs_site/analysis_options.yaml',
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
  final include = options['include'];
  for (final value in include is YamlList ? include : [?include]) {
    if (value is! String ||
        !(_standardIncludes.contains(value) || _includesRoot(value, path))) {
      yield 'include is not reviewed: $value';
    }
  }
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
  if (_standaloneTools.contains(path) && !inheritsRoot) return;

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

bool _includesRoot(String include, String path) =>
    path != _optionsFile &&
    p.normalize(p.join(p.dirname(path), include)) == _optionsFile;

// Lists of includes are merged in order. Requiring the root last keeps
// optional lint bundles (e.g. flutter_lints) from weakening its guard.
bool _inheritsRoot(YamlMap options, String path) {
  final include = options['include'];
  final last = include is YamlList ? include.lastOrNull : include;
  return last is String && _includesRoot(last, path);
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

  for (final path in ['lib', 'packages', 'features', 'tools', 'test']) {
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
      inheritsRoot: _inheritsRoot(options, path),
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
    const path = 'features/owner/pages/analysis_options.yaml';
    expect(_inheritsRoot(options, path), isTrue);
    expect(
      _weakenedOptions(options, inheritsRoot: true, path: path),
      hasLength(3),
    );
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

  test('rejects an unreviewed include even when the root is included last', () {
    final options = loadYaml('''
include:
  - extra_options.yaml
  - package:flutter_lints/flutter.yaml
  - ../../analysis_options.yaml
''') as YamlMap;
    const path = 'packages/owner/analysis_options.yaml';
    expect(_inheritsRoot(options, path), isTrue);
    expect(_weakenedOptions(options, inheritsRoot: true, path: path), [
      'include is not reviewed: extra_options.yaml',
    ]);
  });

  test('neither root nor member options may exclude pubspecs', () {
    final options = loadYaml('''
analyzer:
  exclude:
    - pubspec.yaml
  errors:
    implementation_imports: error
    invalid_use_of_internal_member: error
linter:
  rules:
    implementation_imports: true
''') as YamlMap;
    for (final path in [_optionsFile, 'packages/owner/analysis_options.yaml']) {
      expect(
        _weakenedOptions(
          options,
          inheritsRoot: path != _optionsFile,
          path: path,
        ),
        ['analyzer.exclude pattern is not reviewed: pubspec.yaml'],
      );
    }
  });

  test('checks nested options but ignores build and test fixtures', () {
    final root = Directory.systemTemp.createTempSync('analysis-options-');
    addTearDown(() => root.deleteSync(recursive: true));
    const nested = 'packages/owner/lib/src/analysis_options.yaml';
    const tool = 'tools/sample/analysis_options.yaml';
    const tests = 'test/architecture/analysis_options.yaml';
    for (final path in [
      nested,
      tool,
      tests,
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
    expect(_nestedOptions(root.path), [nested, tool, tests]);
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

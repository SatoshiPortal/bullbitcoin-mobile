import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:path/path.dart' as p;

import 'atlas_paths.dart';

// Pin both halves of Flutter's generated registration, including the SDK
// import. A manifest check alone cannot tell us what Flutter emitted.
const _expectedImports = [
  'package:flutter_web_plugins/flutter_web_plugins.dart',
  'package:sensors_plus/src/sensors_plus_web.dart',
  'package:share_plus/src/share_plus_web.dart',
  'package:url_launcher_web/url_launcher_web.dart',
];
const _expectedClasses = [
  'SharePlusWebPlugin',
  'UrlLauncherPlugin',
  'WebSensorsPlugin',
];

typedef WebPluginRegistrant = ({List<String> imports, List<String> classes});

WebPluginRegistrant parseWebPluginRegistrant(String source) {
  final unit = parseString(content: source).unit;
  final calls = _PluginRegistrations();
  unit.accept(calls);
  final imports = [
    for (final directive in unit.directives.whereType<ImportDirective>()) ...[
      directive.uri.stringValue ?? directive.uri.toSource(),
      // Keep conditional URIs visible even if Flutter starts generating them.
      for (final config in directive.configurations)
        config.uri.stringValue ?? config.uri.toSource(),
    ],
  ];
  return (imports: imports..sort(), classes: calls.classes..sort());
}

class _PluginRegistrations extends RecursiveAstVisitor<void> {
  final classes = <String>[];

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name == 'registerWith') {
      classes.add(node.target?.toSource() ?? '<unqualified>');
    }
    super.visitMethodInvocation(node);
  }
}

Iterable<File> atlasWebPluginRegistrants() sync* {
  final build = Directory(
    p.join(
      atlasRepositoryRoot,
      'packages',
      'atlas',
      '.dart_tool',
      'flutter_build',
    ),
  );
  if (!build.existsSync()) return;
  for (final directory in build.listSync().whereType<Directory>()) {
    final registrant = File(
      p.join(directory.path, 'web_plugin_registrant.dart'),
    );
    if (registrant.existsSync()) yield registrant;
  }
}

List<String> webPluginRegistrantErrors(WebPluginRegistrant registrant) => [
  if (!_sameList(registrant.imports, _expectedImports))
    'Expected imports $_expectedImports, got ${registrant.imports}',
  if (!_sameList(registrant.classes, _expectedClasses))
    'Expected plugin classes $_expectedClasses, got ${registrant.classes}',
];

bool _sameList(List<String> actual, List<String> expected) =>
    actual.length == expected.length &&
    Iterable<int>.generate(expected.length)
        .every((index) => actual[index] == expected[index]);

void main() {
  final files = atlasWebPluginRegistrants().toList();
  if (files.isEmpty) {
    stderr.writeln('No Flutter-generated Atlas web plugin registrant found');
    exitCode = 1;
    return;
  }
  for (final file in files) {
    final errors = webPluginRegistrantErrors(
      parseWebPluginRegistrant(file.readAsStringSync()),
    );
    if (errors.isEmpty) {
      stdout.writeln('Verified Atlas web plugin registrant: ${file.path}');
    } else {
      stderr.writeln('${file.path}:\n${errors.join('\n')}');
      exitCode = 1;
    }
  }
}

import 'dart:io';

import 'package:analyzer/dart/ast/ast.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

final featurePagesPath = RegExp(r'^features/([^/]+)/pages$');

Map<Object?, Object?> readPubspec(String directory) =>
    loadYaml(File(p.join(directory, 'pubspec.yaml')).readAsStringSync())
        as YamlMap;

Map<String, String> workspaceMembers() => {
  for (final path in (readPubspec('.')['workspace'] as List).cast<String>())
    readPubspec(path)['name'] as String: path,
};

String? sourceOwner(String path, Map<String, String> members) {
  MapEntry<String, String>? owner;
  for (final member in members.entries) {
    if (path.startsWith('${member.value}/') &&
        (owner == null || member.value.length > owner.value.length)) {
      owner = member;
    }
  }
  return owner?.key;
}

Iterable<String> directiveUris(Directive directive) => <String?>[
  if (directive is UriBasedDirective) directive.uri.stringValue,
  if (directive is NamespaceDirective)
    ...directive.configurations.map((config) => config.uri.stringValue),
  if (directive is PartOfDirective) directive.uri?.stringValue,
].whereType<String>();

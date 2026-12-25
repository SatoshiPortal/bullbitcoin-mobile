import 'dart:io';

import 'package:yaml/yaml.dart';

Directory catalogueDirectory(String member) {
  var root = Directory.current.absolute;
  while (!File('${root.path}/packages/bull_ui/l10n.yaml').existsSync()) {
    final parent = root.parent;
    if (parent.path == root.path) throw StateError('Repository root not found');
    root = parent;
  }
  final owner = '${root.path}/$member';
  final pages = File('$owner/pages/l10n.yaml');
  final config = pages.existsSync() ? pages : File('$owner/l10n.yaml');
  final yaml = loadYaml(config.readAsStringSync()) as YamlMap;
  final path = yaml['arb-dir'];
  if (path is! String || path.isEmpty) {
    throw StateError('Missing arb-dir in ${config.path}');
  }
  return Directory.fromUri(config.parent.uri.resolve(path));
}

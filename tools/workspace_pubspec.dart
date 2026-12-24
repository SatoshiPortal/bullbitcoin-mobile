import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

Map<String, Object?> readWorkspacePubspec(String directory) {
  final file = File(p.join(directory, 'pubspec.yaml'));
  final manifest = loadYaml(file.readAsStringSync());
  return manifest == null
      ? const {}
      : (manifest as Map).cast<String, Object?>();
}

// Writes the Dart registry the app atlas viewer compiles against.
//
// Run from the repository root:
//
//     fvm dart run tools/atlas/generate_registry.dart
//     make atlas-registry
//
// Reads `atlas/manifest.yaml` through the same parser as `make atlas-check`
// and rewrites `lib/atlas/atlas_entries.g.dart`. Deterministic: the manifest is
// the only input. Commit the result with the manifest change.
library;

import 'dart:io';

import 'atlas_manifest.dart';
import 'atlas_registry.dart';

void main(List<String> arguments) {
  final manifestPath = _manifestPath(arguments);
  final String source;
  try {
    source = buildAtlasRegistry(manifestPath);
  } on AtlasManifestException catch (error) {
    stderr.writeln('atlas registry: $error');
    exitCode = 2;
    return;
  }
  File(atlasRegistryPath).writeAsStringSync(source);
  final entries = loadAtlasManifest(manifestPath).entries.length;
  stdout.writeln(
    'atlas registry: wrote $atlasRegistryPath ($entries entries) '
    'from $manifestPath.',
  );
}

String _manifestPath(List<String> arguments) {
  const defaultPath = 'atlas/manifest.yaml';
  for (var index = 0; index < arguments.length; index++) {
    final argument = arguments[index];
    if (argument == '--manifest' && index + 1 < arguments.length) {
      return arguments[index + 1];
    }
    if (argument.startsWith('--manifest=')) {
      return argument.substring('--manifest='.length);
    }
  }
  return defaultPath;
}

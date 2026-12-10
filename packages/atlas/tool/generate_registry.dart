// Writes the Dart registry the app atlas viewer compiles against.
//
// Run from the repository root:
//
//     fvm dart packages/atlas/tool/generate_registry.dart
//     make atlas-registry
//
// Reads `packages/atlas/manifest.yaml` through the same parser as
// `make atlas-check` and rewrites `packages/atlas/lib/atlas_entries.g.dart`.
// Deterministic: the manifest is the only input. Commit the result with the
// manifest change.
library;

import 'dart:io';

import 'atlas_manifest.dart';
import 'atlas_paths.dart';
import 'atlas_registry.dart';

void main() {
  final String source;
  try {
    source = buildAtlasRegistry();
  } on AtlasManifestException catch (error) {
    stderr.writeln('atlas registry: $error');
    exitCode = 2;
    return;
  }
  File(atlasRegistryPath).writeAsStringSync(source);
  final entries = loadAtlasManifest(atlasManifestPath).entries.length;
  stdout.writeln(
    'atlas registry: wrote $atlasRegistryRelativePath ($entries entries) '
    'from $atlasManifestRelativePath.',
  );
}

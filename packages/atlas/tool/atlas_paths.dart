// The one place that knows where the atlas lives in the repository.
//
// The atlas is a workspace member, yet the routing table it describes is the
// app's: the scanner reads the repository root's `lib/` and `features/`, and
// the manifest and its generated registry are committed paths under this
// package. The make targets run from the repository root while the package
// tests run with `packages/atlas` as the working directory, so the repository
// root is resolved by walking up from the working directory instead of being
// hard-coded as `.`.
//
// Every other atlas file uses these constants; none repeats a path.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

/// The manifest, relative to the repository root.
const atlasManifestRelativePath = 'packages/atlas/manifest.yaml';

/// The generated registry, relative to the repository root.
const atlasRegistryRelativePath = 'packages/atlas/lib/atlas_entries.g.dart';

/// The repository root: the nearest ancestor of the working directory whose
/// `pubspec.yaml` declares the app package.
final String atlasRepositoryRoot = _repositoryRoot();

/// Absolute path of [atlasManifestRelativePath].
String get atlasManifestPath =>
    p.join(atlasRepositoryRoot, atlasManifestRelativePath);

/// Absolute path of [atlasRegistryRelativePath].
String get atlasRegistryPath =>
    p.join(atlasRepositoryRoot, atlasRegistryRelativePath);

String _repositoryRoot() {
  var directory = p.normalize(Directory.current.absolute.path);
  while (true) {
    final pubspec = File(p.join(directory, 'pubspec.yaml'));
    if (pubspec.existsSync() &&
        RegExp(
          r'^name: bb_mobile$',
          multiLine: true,
        ).hasMatch(pubspec.readAsStringSync())) {
      return directory;
    }
    final parent = p.dirname(directory);
    if (parent == directory) {
      throw StateError(
        'the app atlas could not find the repository root: no pubspec.yaml '
        'declaring `name: bb_mobile` above $directory',
      );
    }
    directory = parent;
  }
}

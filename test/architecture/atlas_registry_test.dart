import 'dart:io';

import 'package:bb_mobile/atlas/atlas_entries.g.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tools/atlas/atlas_manifest.dart';
import '../../tools/atlas/atlas_registry.dart';

/// Guards the committed registry the dev viewer compiles against.
///
/// The expected text is computed in-process from `atlas/manifest.yaml`, the
/// same way `make atlas-registry` writes it: no shelling out, no skippable
/// comparison.
void main() {
  test(
    'lib/atlas/atlas_entries.g.dart is a fresh generation of the manifest',
    () {
      final expected = buildAtlasRegistry('atlas/manifest.yaml');
      final file = File(atlasRegistryPath);

      expect(
        file.existsSync(),
        isTrue,
        reason: 'Run make atlas-registry and commit $atlasRegistryPath.',
      );
      expect(
        file.readAsStringSync(),
        expected,
        reason:
            '$atlasRegistryPath is stale against atlas/manifest.yaml: '
            'run make atlas-registry and commit the result.',
      );
    },
  );

  test('the committed registry carries the manifest hash and data', () {
    final manifestBytes = File('atlas/manifest.yaml').readAsBytesSync();
    final hash = sha256.convert(manifestBytes).toString();

    expect(atlasGeneratedFrom, hash);
    expect(atlasEntries, isNotEmpty);
    expect(
      atlasEntries.map((entry) => entry.id).toSet(),
      hasLength(atlasEntries.length),
      reason: 'registry ids must stay unique',
    );
  });

  test('the registry decodes the same entries as the manifest', () {
    // A structural cross-check: the committed Dart constants must describe the
    // manifest records even if both texts were regenerated together.
    final manifest = loadAtlasManifest('atlas/manifest.yaml');
    expect(atlasEntries, hasLength(manifest.entries.length));
    for (final (index, entry) in atlasEntries.indexed) {
      final record = manifest.entries[index];
      expect(entry.id, record.id);
      expect(entry.flow, record.flow);
      expect(entry.title, record.title);
      expect(entry.kind, record.kind);
      expect(entry.name, record.name);
      expect(entry.path, record.path);
      expect(entry.source, record.source);
      expect(entry.status, record.status);
      expect(entry.note, record.note);
    }
  });
}

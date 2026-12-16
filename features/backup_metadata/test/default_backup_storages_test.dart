import 'package:backup_metadata/src/backup_metadata_feature.dart';
import 'package:backup_storage/backup_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final platform in TargetPlatform.values) {
    test('default folder destination on $platform', () {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      final storages = defaultBackupStorages(_UnusedFolderGrantStore());

      expect(
        storages.whereType<FolderBackupStorage>(),
        hasLength(
          platform == TargetPlatform.iOS || platform == TargetPlatform.android
              ? 1
              : 0,
        ),
      );
    });
  }
}

final class _UnusedFolderGrantStore implements FolderGrantStore {
  @override
  Future<T> exclusive<T>(Future<T> Function() operation) =>
      throw UnimplementedError();

  @override
  Future<String?> read() => throw UnimplementedError();

  @override
  Future<void> write(String? state) => throw UnimplementedError();
}

import 'package:backup_metadata/backup_metadata.dart';
import 'package:backup_storage/backup_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a folder pick failure never leaks the storage failure family', () {
    expect(
      BackupMetadata.folderSelectionFailure(
        const BackupStorageCancelledFailure(),
      ),
      isA<BackupMetadataCancelledFailure>(),
    );
    expect(
      BackupMetadata.folderSelectionFailure(
        const BackupStoragePermissionRevokedFailure(),
      ),
      isA<BackupMetadataAccessLostFailure>(),
    );
    expect(
      BackupMetadata.folderSelectionFailure(
        const BackupStorageUnavailableFailure(retryable: false),
      ),
      isA<BackupMetadataUnexpectedFailure>(),
    );
  });
}

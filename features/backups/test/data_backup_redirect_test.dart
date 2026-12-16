import 'package:backups/src/backups_feature.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a hidden data backup route leaves for the backup settings', () {
    expect(
      BackupsFeature.redirectHiddenDataBackup(
        available: false,
        location: '/settings/backup-settings/data-backup',
      ),
      '/settings/backup-settings',
    );
  });

  test('an available data backup route stays', () {
    expect(
      BackupsFeature.redirectHiddenDataBackup(
        available: true,
        location: '/settings/backup-settings/data-backup',
      ),
      isNull,
    );
  });
}

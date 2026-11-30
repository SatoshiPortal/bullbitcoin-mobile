import 'dart:io';

/// True when a regular file exists at [path]. A directory or a link is not a
/// member of a SQLite family.
bool fileMemberPresent(String path) =>
    FileSystemEntity.typeSync(path, followLinks: false) ==
    FileSystemEntityType.file;

/// True when a quarantined copy of [file] or of one of its sidecars survives.
///
/// The owner repair path moves a file it could not read to `<name>.unreadable-N`
/// and can leave a replacement at the original path. For the rescue, any such
/// entry makes the family ambiguous: the replacement is not proven to be the
/// source the users' labels were written to.
bool quarantineMemberPresent(File file) {
  final parent = file.parent;
  if (!parent.existsSync()) return false;
  final basename = file.uri.pathSegments.last;
  final members = [
    basename,
    '$basename-wal',
    '$basename-shm',
    '$basename-journal',
  ];
  try {
    for (final entry in parent.listSync(followLinks: false)) {
      final name = entry.uri.pathSegments.last;
      for (final member in members) {
        if (name.startsWith('$member.unreadable-')) return true;
      }
    }
  } on FileSystemException {
    // An unlistable directory is not evidence that no quarantine exists.
    // Report presence so the caller fails closed on an ambiguous family
    // instead of declaring it clean.
    return true;
  }
  return false;
}

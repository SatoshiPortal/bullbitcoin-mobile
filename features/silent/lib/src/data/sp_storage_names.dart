/// Names the SP account uses on disk. Must match what bwk writes, so they live
/// with the data layer that reads and clears them.
abstract class SpStorageNames {
  /// Account directory under the app documents dir, also the bwk account name.
  static const String accountName = 'sp';

  /// Sentinel file placed inside `{appDocs}/{accountName}` BEFORE the account
  /// dir is recursively deleted on revoke. If the delete subsequently fails
  /// (e.g. transient file-locked on Android/iOS because the SP notification
  /// thread still holds the sqlite handle, or iOS document-protection
  /// denial), the repository refuses to load any wallet from a dir containing
  /// this file. This prevents a stale on-disk wallet from being reloaded
  /// after a failed revoke.
  static const String revokedSentinelFile = '.revoked';

  /// bwk's per-directory advisory-lock sentinel, `{accountName}/.lock`. bwk
  /// holds an OS flock on it to refuse a second CROSS-process opener; on mobile
  /// there is only one process, so a lock present at open time is always a
  /// disposed session whose Rust handle Dart has not GC'd yet. The repository
  /// clears it before reopening (sqlite WAL keeps the brief in-process overlap
  /// safe). Must match bwk persist's lock filename.
  static const String lockFile = '.lock';

  /// The header store's own advisory-lock sentinel. It lives in the same
  /// directory but locks a per-file path rather than the shared `.lock`, so
  /// clearing only [lockFile] leaves this one held and the next create fails
  /// with "already opened by another instance". Must match bwk's header
  /// backend filename plus persist's lock suffix.
  static const String headerLockFile = 'headers.bin.lock';

  /// Every advisory lock the repository clears before reopening an account.
  static const List<String> lockFiles = [lockFile, headerLockFile];

  /// Pending-scan marker inside the account dir. Written when the user turns
  /// scanning on, so a restart resumes the catch-up however long it is, and
  /// deleted when the scanner catches up, when scanning is turned off and when
  /// the cursor is cleared. Not a bwk file: the app owns its name and format.
  static const String pendingScanFile = '.pending-scan';

  /// Marker inside the account dir holding [storageFormat]. Written once bwk
  /// has created the account, so a directory that holds data without the
  /// current marker holds data from an older format. Not a bwk file: the app
  /// owns its name and format.
  static const String storageFormatFile = '.storage-format';

  /// The format of the account data this bwk reads and writes. Raised when a
  /// bwk upgrade can no longer open what the previous one stored; data in an
  /// older format is deleted and comes back with a rescan.
  ///
  /// 2: silent payment coins and transactions hold their proof state.
  static const int storageFormat = 2;
}

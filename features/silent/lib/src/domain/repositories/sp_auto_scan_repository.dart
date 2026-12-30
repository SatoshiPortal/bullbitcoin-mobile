import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/silent_failure.dart';

/// Persists whether scanning is on, and caches the value so the sync path and
/// the UI can read it without an await.
///
/// On, the scanner runs whenever the app is in front. Off, nothing scans.
///
/// The cache lives here rather than in a separate holder so there is one owner
/// of the value: [isEnabledNow] is the cached view of what [save] last wrote
/// and what [warmUp] read back at startup.
abstract interface class SpAutoScanRepository {
  /// The cached choice. On until the user or the month rule turns it off, so
  /// a read before [warmUp] reports on rather than guessing.
  bool get isEnabledNow;

  /// Every change of [isEnabledNow], whoever made it: the user, or the month
  /// rule turning scanning off for a wallet too far behind to catch up
  /// unasked.
  Stream<bool> get changes;

  /// Seed the cache from storage. Called once at startup.
  Future<Result<void, SilentFailure>> warmUp();

  Future<Result<void, SilentFailure>> save({required bool isEnabled});
}

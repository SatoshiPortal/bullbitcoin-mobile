import 'package:sync/sync.dart' show SyncFailure;

final class OverviewSyncException implements Exception {
  final SyncFailure failure;

  const OverviewSyncException(this.failure);

  @override
  String toString() => 'OverviewSyncException(${failure.logCode})';
}

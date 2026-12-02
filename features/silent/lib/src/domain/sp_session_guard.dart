import 'dart:async';

/// Serializes the operations that tear the SP session down and rebuild it:
/// the backend-config save (recreate) and the wallet delete (revoke).
///
/// Both are slow and both start from the SP settings screen, so a second one
/// can be asked for while the first still runs. The loser waits rather than
/// being refused: a revoke that gave up would leave a live wallet on disk
/// that the user asked to delete.
///
/// Registered as a singleton, because the use cases holding it are factories
/// and a per-instance field would exclude nothing.
class SpSessionGuard {
  Future<void> _tail = Future.value();

  /// Run [body] once every earlier caller has finished. A failing body is
  /// swallowed for the queue only, so one failure does not poison the rest;
  /// the caller still gets its own error.
  Future<T> exclusive<T>(Future<T> Function() body) {
    final result = _tail.then((_) => body());
    _tail = result.then((_) {}, onError: (_) {});
    return result;
  }
}

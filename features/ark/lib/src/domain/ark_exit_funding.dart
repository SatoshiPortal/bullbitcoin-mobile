import 'dart:async';

import 'package:primitives/primitives.dart';

/// What started emergency exits need from the user, while the app runs.
final class ArkExitFunding {
  final _changes = StreamController<void>.broadcast();
  Sats? _needed;
  int _failures = 0;

  /// Missing from Secure Bitcoin for the exits to continue; null when
  /// nothing is missing.
  Sats? get needed => _needed;

  /// Whether the exits failed to continue more than once in a row. One
  /// failure is retried without a word.
  bool get stuck => _failures > 1;

  bool get needsUser => _needed != null || stuck;

  /// Fires when [needed] or [stuck] changes.
  Stream<void> get changes => _changes.stream;

  /// The exits continue, or wait for a confirmation.
  void proceeds() => _set(null, 0);

  void waitFor(Sats amount) => _set(amount, 0);

  void failed() => _set(null, _failures + 1);

  void _set(Sats? needed, int failures) {
    final before = (_needed, stuck);
    _needed = needed;
    _failures = failures;
    if (before != (_needed, stuck) && !_changes.isClosed) _changes.add(null);
  }

  Future<void> close() => _changes.close();
}

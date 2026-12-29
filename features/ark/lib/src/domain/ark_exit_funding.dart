import 'dart:async';

import 'package:primitives/primitives.dart';

/// What started emergency exits need from the user, while the app runs.
final class ArkExitFunding {
  final _changes = StreamController<void>.broadcast();
  Sats? _needed;
  bool _feesTooHigh = false;
  int _failures = 0;

  /// Missing from Secure Bitcoin for the exits to continue; null when
  /// nothing is missing.
  Sats? get needed => _needed;

  /// Whether the exits wait because their fees are now more than their
  /// coins are worth.
  bool get feesTooHigh => _feesTooHigh;

  /// Whether the exits failed to continue more than once in a row. One
  /// failure is retried without a word.
  bool get stuck => _failures > 1;

  bool get needsUser => _needed != null || _feesTooHigh || stuck;

  /// Fires when [needed], [feesTooHigh] or [stuck] changes.
  Stream<void> get changes => _changes.stream;

  /// The exits continue, or wait for a confirmation.
  void proceeds() => _set(null, 0);

  void waitFor(Sats amount) => _set(amount, 0);

  void waitForFees() => _set(null, 0, feesTooHigh: true);

  void failed() => _set(null, _failures + 1);

  void _set(Sats? needed, int failures, {bool feesTooHigh = false}) {
    final before = (_needed, _feesTooHigh, stuck);
    _needed = needed;
    _feesTooHigh = feesTooHigh;
    _failures = failures;
    if (before != (_needed, _feesTooHigh, stuck) && !_changes.isClosed) {
      _changes.add(null);
    }
  }

  Future<void> close() => _changes.close();
}

import 'dart:async';

import 'package:ark/ark.dart' show ArkExitFees;
import 'package:primitives/primitives.dart';

/// What started emergency exits need from the user, while the app runs.
final class ArkExitFunding {
  final _changes = StreamController<void>.broadcast();
  Sats? _needed;
  ArkExitFees? _toApprove;
  int _failures = 0;

  /// What the exits under way were last seen to cost; null until the app checked them.
  ArkExitFees? fees;

  /// Missing from Secure Bitcoin for the exits to continue; null when
  /// nothing is missing.
  Sats? get needed => _needed;

  /// The fees the exits wait for the user to accept; null when they do not.
  ArkExitFees? get toApprove => _toApprove;

  /// Whether the exits failed to continue more than once in a row. One
  /// failure is retried without a word.
  bool get stuck => _failures > 1;

  bool get needsUser => _needed != null || _toApprove != null || stuck;

  /// Fires when [needed], [toApprove] or [stuck] changes.
  Stream<void> get changes => _changes.stream;

  /// The exits continue, or wait for a confirmation.
  void proceeds() => _set(null, 0);

  void waitFor(Sats amount) => _set(amount, 0);

  void waitForApproval(ArkExitFees fees) => _set(null, 0, toApprove: fees);

  void failed() => _set(null, _failures + 1);

  void _set(Sats? needed, int failures, {ArkExitFees? toApprove}) {
    final before = (_needed, _toApprove, stuck);
    _needed = needed;
    _toApprove = toApprove;
    _failures = failures;
    if (before != (_needed, _toApprove, stuck) && !_changes.isClosed) {
      _changes.add(null);
    }
  }

  Future<void> close() => _changes.close();
}

import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart' as secrets;
import 'package:startup/src/data/legacy_rescue_serial_queue.dart';
import 'package:startup/src/domain/app_startup_failure.dart';
import 'package:startup/src/domain/legacy_rescue_ports.dart';

/// Opens the terminal rescue over the engine that owns the previous install's
/// storage. Production uses [secrets.LegacyRescue.open]; tests inject the
/// package's transport seam.
///
/// [cancellation] is the opening's hold on the attempt: the opener stops before
/// it prepares the store when this token is cancelled during the classification,
/// and closes a preparation it already adopted on the engine.
typedef LegacyRescueOpener =
    Future<Result<secrets.LegacyRescueAdmission, secrets.LegacyRescueFailure>>
    Function({secrets.LegacyRescueCancellation? cancellation});

/// The real [LegacyRescuePort]: one native rescue, serialized.
///
/// Only safe values leave this class. The phrases it hands back are sealed
/// handles; failures are this feature's own family; no PIN, word or passphrase
/// is kept, logged or put in a failure.
final class LegacyRescueAdapter implements LegacyRescuePort {
  final LegacyRescueOpener _open;
  final LegacyRescueSerialQueue _queue = LegacyRescueSerialQueue();

  secrets.LegacyRescue? _rescue;

  /// The opening this adapter started and no rescue has answered yet. Closing
  /// cancels it, so a preparation that would otherwise run for a screen that
  /// went away is stopped on the engine.
  secrets.LegacyRescueCancellation? _opening;

  /// Bumped by [close]. A request captures it when it is submitted, so an
  /// answer that settles after the session ended is dropped instead of adopted.
  int _generation = 0;

  LegacyRescueAdapter({LegacyRescueOpener? open})
    : _open = open ?? secrets.LegacyRescue.open;

  @override
  Future<Result<LegacyRescueAdmission, LegacyRescueFailure>> open() {
    final generation = _generation;
    return _queue.run(() => _openOnce(generation));
  }

  @override
  Future<Result<List<LegacyRescuePhrase>, LegacyRescueFailure>> reveal(
    String pin,
  ) {
    final generation = _generation;
    return _queue.run(() => _reveal(pin, generation));
  }

  @override
  Future<Result<void, LegacyRescueFailure>> close() async {
    // The local session ends now, before the native close, so a handle already
    // handed out stops being current and a reveal still in flight cannot
    // repopulate anything when it settles. The close is not queued behind that
    // read: its `lock` must interrupt it.
    final opening = _opening;
    _opening = null;
    final rescue = _detach();
    if (opening != null) {
      try {
        final _ = await opening.cancel();
      } on Exception {
        // The local session is over; only the native confirmation is missing.
      }
    }
    if (rescue == null) return const Ok<void, LegacyRescueFailure>(null);
    try {
      return (await rescue.close()).mapErr(_closeFailure);
    } on Exception {
      return const Err(LegacyRescueUnexpectedFailure());
    }
  }

  Future<Result<LegacyRescueAdmission, LegacyRescueFailure>> _openOnce(
    int generation,
  ) async {
    if (generation != _generation) {
      // The session that submitted this open ended before its turn: nothing
      // native may run for it.
      return const Err(LegacyRescueStoreAmbiguousFailure());
    }
    final previous = _rescue;
    if (previous != null) {
      // A second open replaces the session this adapter held. The generation is
      // not bumped: this call belongs to it.
      _rescue = null;
      await _closeQuietly(previous);
    }

    final cancellation = secrets.LegacyRescueCancellation();
    _opening = cancellation;
    try {
      final result = await _open(cancellation: cancellation);
      if (generation != _generation) {
        if (result case Ok(value: secrets.LegacyRescueReady(:final rescue))) {
          await _closeQuietly(rescue);
        }
        return const Err(LegacyRescueStoreAmbiguousFailure());
      }
      return switch (result) {
        Err(:final failure) => Err(_admissionFailure(failure)),
        Ok(:final value) => switch (value) {
          secrets.LegacyRescueReady(:final rescue) => _adopt(rescue),
          // A store with nothing this rescue can back up is terminal on this
          // screen; it is never the ordinary startup continuing.
          secrets.LegacyRescueBlocked() ||
          secrets.LegacyRescueNotApplicable() => const Ok(
            LegacyRescueBlocked(),
          ),
        },
      };
    } on Exception {
      return const Err(LegacyRescueUnexpectedFailure());
    } finally {
      if (identical(_opening, cancellation)) _opening = null;
    }
  }

  Result<LegacyRescueAdmission, LegacyRescueFailure> _adopt(
    secrets.LegacyRescue rescue,
  ) {
    final state = rescue.state;
    _rescue = rescue;
    return Ok(
      LegacyRescueReady(
        pinRequired: state.pinRequired,
        seedCount: state.seedCount,
        pinLockout: state.retryAfter,
      ),
    );
  }

  Future<Result<List<LegacyRescuePhrase>, LegacyRescueFailure>> _reveal(
    String pin,
    int generation,
  ) async {
    final rescue = _rescue;
    if (generation != _generation || rescue == null) {
      return const Err(LegacyRescuePinUnavailableFailure());
    }
    final result = await rescue.reveal(pin);
    if (generation != _generation || !identical(rescue, _rescue)) {
      // The session that submitted this reveal ended while it ran: its answer
      // is dropped and never handed to a screen that no longer asked.
      return const Err(LegacyRescuePinUnavailableFailure());
    }
    return switch (result) {
      Err(:final failure) => Err(_revealFailure(failure)),
      Ok(:final value) => Ok(
        List<LegacyRescuePhrase>.unmodifiable([
          for (final seed in value) LegacyRescuedPhrase(seed),
        ]),
      ),
    };
  }

  /// Ends the local session at call time, before any native close.
  secrets.LegacyRescue? _detach() {
    _generation++;
    final rescue = _rescue;
    _rescue = null;
    return rescue;
  }

  Future<void> _closeQuietly(secrets.LegacyRescue rescue) async {
    try {
      final _ = await rescue.close();
    } on Exception {
      // Best effort: the local session is already over.
    }
  }

  LegacyRescueFailure _admissionFailure(secrets.LegacyRescueFailure failure) {
    return switch (failure) {
      secrets.LegacyStoreUnavailableFailure(:final problem) => _storeFailure(
        problem,
      ),
      // A stored seed the reader could not open is a wallet the user held: it
      // is the support state, not a partial list.
      _ => const LegacyRescueStoreUnreadableFailure(),
    };
  }

  LegacyRescueFailure _revealFailure(secrets.LegacyRescueFailure failure) {
    return switch (failure) {
      secrets.LegacyPinRejectedFailure() =>
        const LegacyRescuePinRejectedFailure(),
      secrets.LegacyPinLockedFailure(:final retryAfter) =>
        LegacyRescuePinLockedFailure(_seconds(retryAfter)),
      // The attempt budget could not be read or committed, or the rescue is no
      // longer the one this call belongs to. Not evidence about the PIN.
      secrets.LegacyRescueThrottleUnavailableFailure() ||
      secrets.LegacyRescueNotAuthorizedFailure() ||
      secrets.LegacyRescueUnavailableFailure() =>
        const LegacyRescuePinUnavailableFailure(),
      secrets.LegacySeedUnreadableFailure() =>
        const LegacyRescueStoreUnreadableFailure(),
      secrets.LegacyStoreUnavailableFailure(:final problem) => _storeFailure(
        problem,
      ),
    };
  }

  /// A native session the engine did not confirm it ended. The local session is
  /// already over; what this screen can no longer assert is that the store it
  /// read is the one still on disk, so it is treated as an ambiguous store.
  static LegacyRescueFailure _closeFailure(
    secrets.LegacyRescueFailure failure,
  ) {
    return switch (failure) {
      secrets.LegacyStoreUnavailableFailure(:final problem) => _storeFailure(
        problem,
      ),
      _ => const LegacyRescueStoreAmbiguousFailure(),
    };
  }

  static LegacyRescueFailure _storeFailure(secrets.LegacyStoreProblem problem) {
    return switch (problem) {
      secrets.LegacyStoreProblem.locked ||
      secrets.LegacyStoreProblem.unreadable =>
        const LegacyRescueStoreUnreadableFailure(),
      secrets.LegacyStoreProblem.changed ||
      secrets.LegacyStoreProblem.inconsistent ||
      secrets.LegacyStoreProblem.unsupported =>
        const LegacyRescueStoreAmbiguousFailure(),
    };
  }

  static int _seconds(Duration duration) =>
      duration <= Duration.zero ? 0 : (duration.inMilliseconds / 1000).ceil();
}

/// The sealed handle of one revealed recovery phrase.
///
/// Only [LegacyRescueAdapter] constructs it, and it has no getter for the
/// words: the package keeps the phrase behind its sealed view. It stops being
/// current as soon as the rescue that produced it closes.
final class LegacyRescuedPhrase implements LegacyRescuePhrase {
  final secrets.LegacySeed seed;

  const LegacyRescuedPhrase(this.seed);

  @override
  bool get hasPassphrase => seed.hasPassphrase;

  @override
  bool get isCurrent => seed.isCurrent;
}

import 'package:primitives/primitives.dart';

import 'package:legacy_rescue/src/domain/legacy_rescue_backup.dart';
import 'package:legacy_rescue/src/data/legacy_rescue_serial_queue.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_failure.dart';
import 'package:legacy_rescue/src/domain/repositories/legacy_rescue_repository.dart';
import 'package:legacy_rescue/src/domain/legacy_seed.dart';
import 'package:legacy_rescue/src/public/legacy_rescue.dart';

/// Opens the terminal rescue over the engine that owns the previous install's
/// storage. Production uses [LegacyRescue.open]; tests inject the package's
/// transport seam.
///
/// [cancellation] is the opening's hold on the attempt: the opener stops before
/// it prepares the store when this token is cancelled during the classification,
/// and closes a preparation it already adopted on the engine.
typedef LegacyRescueOpener =
    Future<Result<LegacyStoreAdmission, LegacyRescueFailure>> Function({
      LegacyRescueCancellation? cancellation,
    });

/// The real [LegacyRescueRepository]: one native rescue, serialized.
///
/// Only safe values leave this class. The phrases it hands back are sealed
/// handles; failures are this feature's own family; no PIN, word or passphrase
/// is kept, logged or put in a failure.
final class LegacyRescueRepositoryImpl implements LegacyRescueRepository {
  final LegacyRescueOpener _open;
  final LegacyRescueSerialQueue _queue = LegacyRescueSerialQueue();

  LegacyRescue? _rescue;

  /// The opening this adapter started and no rescue has answered yet. Closing
  /// cancels it, so a preparation that would otherwise run for a screen that
  /// went away is stopped on the engine.
  LegacyRescueCancellation? _opening;

  /// Bumped by [close]. A request captures it when it is submitted, so an
  /// answer that settles after the session ended is dropped instead of adopted.
  int _generation = 0;

  LegacyRescueRepositoryImpl({LegacyRescueOpener? open})
    : _open = open ?? LegacyRescue.open;

  @override
  Future<Result<LegacyRescueAdmission, LegacyRescueFailure>> open() {
    final generation = _generation;
    return _queue.run(() => _openOnce(generation));
  }

  @override
  Future<Result<LegacyRescueBackup, LegacyRescueFailure>> reveal(String pin) {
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

    final cancellation = LegacyRescueCancellation();
    _opening = cancellation;
    try {
      final result = await _open(cancellation: cancellation);
      if (generation != _generation) {
        if (result case Ok(value: LegacyStoreReadable(:final rescue))) {
          await _closeQuietly(rescue);
        }
        return const Err(LegacyRescueStoreAmbiguousFailure());
      }
      return switch (result) {
        Err(:final failure) => Err(_admissionFailure(failure)),
        Ok(:final value) => switch (value) {
          LegacyStoreReadable(:final rescue) => _adopt(rescue),
          // A store with nothing this rescue can back up is terminal on this
          // screen; it is never the ordinary startup continuing.
          LegacyStoreBlocked() ||
          LegacyStoreNotApplicable() => const Ok(LegacyRescueBlocked()),
        },
      };
    } on Exception {
      return const Err(LegacyRescueUnexpectedFailure());
    } finally {
      if (identical(_opening, cancellation)) _opening = null;
    }
  }

  Result<LegacyRescueAdmission, LegacyRescueFailure> _adopt(
    LegacyRescue rescue,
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

  Future<Result<LegacyRescueBackup, LegacyRescueFailure>> _reveal(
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
        LegacyRescueBackup(
          phrases: List.unmodifiable([
            for (final seed in value.seeds) LegacyRescuedPhrase(seed),
          ]),
          unreadableWallets: value.unreadableWallets,
          mayMissWallets: value.mayMissWallets,
        ),
      ),
    };
  }

  /// Ends the local session at call time, before any native close.
  LegacyRescue? _detach() {
    _generation++;
    final rescue = _rescue;
    _rescue = null;
    return rescue;
  }

  Future<void> _closeQuietly(LegacyRescue rescue) async {
    try {
      final _ = await rescue.close();
    } on Exception {
      // Best effort: the local session is already over.
    }
  }

  LegacyRescueFailure _admissionFailure(LegacyRescueFailure failure) {
    return switch (failure) {
      LegacyStoreUnavailableFailure(:final problem) => _storeFailure(problem),
      LegacySeedUnreadableFailure() ||
      LegacyPinRejectedFailure() ||
      LegacyPinLockedFailure() ||
      LegacyRescueThrottleUnavailableFailure() ||
      LegacyRescueNotAuthorizedFailure() ||
      LegacyRescueUnavailableFailure() =>
        const LegacyRescueStoreUnreadableFailure(),
      // The screen variants are what this class produces; one handed back by
      // the reader is already its own answer.
      LegacyRescueStoreUnreadableFailure() ||
      LegacyRescueStoreAmbiguousFailure() ||
      LegacyRescuePinRejectedFailure() ||
      LegacyRescuePinLockedFailure() ||
      LegacyRescuePinUnavailableFailure() ||
      LegacyRescueUnexpectedFailure() => failure,
    };
  }

  LegacyRescueFailure _revealFailure(LegacyRescueFailure failure) {
    return switch (failure) {
      LegacyPinRejectedFailure() => const LegacyRescuePinRejectedFailure(),
      LegacyPinLockedFailure(:final retryAfter) => LegacyRescuePinLockedFailure(
        _seconds(retryAfter),
      ),
      // The attempt budget could not be read or committed, or the rescue is no
      // longer the one this call belongs to. Not evidence about the PIN.
      LegacyRescueThrottleUnavailableFailure() ||
      LegacyRescueNotAuthorizedFailure() ||
      LegacyRescueUnavailableFailure() =>
        const LegacyRescuePinUnavailableFailure(),
      LegacySeedUnreadableFailure() =>
        const LegacyRescueStoreUnreadableFailure(),
      LegacyStoreUnavailableFailure(:final problem) => _storeFailure(problem),
      LegacyRescueStoreUnreadableFailure() ||
      LegacyRescueStoreAmbiguousFailure() ||
      LegacyRescuePinRejectedFailure() ||
      LegacyRescuePinLockedFailure() ||
      LegacyRescuePinUnavailableFailure() ||
      LegacyRescueUnexpectedFailure() => failure,
    };
  }

  /// A native session the engine did not confirm it ended. The local session is
  /// already over; what this screen can no longer assert is that the store it
  /// read is the one still on disk, so it is treated as an ambiguous store.
  static LegacyRescueFailure _closeFailure(LegacyRescueFailure failure) {
    return switch (failure) {
      LegacyStoreUnavailableFailure(:final problem) => _storeFailure(problem),
      LegacySeedUnreadableFailure() ||
      LegacyPinRejectedFailure() ||
      LegacyPinLockedFailure() ||
      LegacyRescueThrottleUnavailableFailure() ||
      LegacyRescueNotAuthorizedFailure() ||
      LegacyRescueUnavailableFailure() ||
      LegacyRescueStoreUnreadableFailure() ||
      LegacyRescueStoreAmbiguousFailure() ||
      LegacyRescuePinRejectedFailure() ||
      LegacyRescuePinLockedFailure() ||
      LegacyRescuePinUnavailableFailure() ||
      LegacyRescueUnexpectedFailure() =>
        const LegacyRescueStoreAmbiguousFailure(),
    };
  }

  static LegacyRescueFailure _storeFailure(LegacyStoreProblem problem) {
    return switch (problem) {
      LegacyStoreProblem.locked || LegacyStoreProblem.unreadable =>
        const LegacyRescueStoreUnreadableFailure(),
      LegacyStoreProblem.changed ||
      LegacyStoreProblem.inconsistent ||
      LegacyStoreProblem.unsupported =>
        const LegacyRescueStoreAmbiguousFailure(),
    };
  }

  static int _seconds(Duration duration) =>
      duration <= Duration.zero ? 0 : (duration.inMilliseconds / 1000).ceil();
}

/// The sealed handle of one revealed recovery phrase.
///
/// Only [LegacyRescueRepositoryImpl] constructs it, and it has no getter for the
/// words: the package keeps the phrase behind its sealed view. It stops being
/// current as soon as the rescue that produced it closes.
final class LegacyRescuedPhrase implements LegacyRescuePhrase {
  final LegacySeed seed;

  const LegacyRescuedPhrase(this.seed);

  @override
  bool get hasPassphrase => seed.hasPassphrase;

  @override
  bool get isCurrent => seed.isCurrent;
}

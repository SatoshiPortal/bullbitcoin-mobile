import 'dart:async';

import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/src/data/data.dart';
import 'package:secrets/src/domain/domain.dart';

/// What the previous install's storage means for startup.
///
/// The classification is exclusive and never inferred from a failure: only
/// [LegacyRescueReady] allows a PIN gate, and only [LegacyRescueNotApplicable]
/// allows the normal flow to continue as if there were nothing to rescue.
sealed class LegacyRescueAdmission {
  const LegacyRescueAdmission();
}

enum LegacyRescueNotApplicableReason {
  /// No secure store and no trace of a previous install.
  freshInstall,

  /// A store in the current format: the normal upgrade path owns it.
  modernStore,
}

final class LegacyRescueNotApplicable extends LegacyRescueAdmission {
  final LegacyRescueNotApplicableReason reason;

  const LegacyRescueNotApplicable(this.reason);
}

enum LegacyRescueBlockedReason {
  /// A previous install left data but no readable secure store.
  storeMissing,

  /// The store mixes cipher layouts or has markers this build cannot own.
  storeAmbiguous,
}

/// The rescue must not run and must not be replaced by a confirmation or a
/// delete instruction. The terminal screen offers support, never a fresh start.
final class LegacyRescueBlocked extends LegacyRescueAdmission {
  final LegacyRescueBlockedReason reason;

  const LegacyRescueBlocked(this.reason);
}

/// A legacy store this rescue can read, once the historical PIN is accepted.
final class LegacyRescueReady extends LegacyRescueAdmission {
  final LegacyRescue rescue;

  const LegacyRescueReady(this.rescue);
}

/// What the previous install's storage looks like, without opening anything.
///
/// [normal] is a fresh install or a store in the current format: the ordinary
/// flow owns it. [legacyCandidate] is a store filed under one of the historical
/// ciphers, which only the foreground rescue may read. [blocked] is surviving
/// data without a readable store, or cipher layouts this build cannot own:
/// neither a restore offer nor a delete.
enum LegacyRescuePresence { normal, legacyCandidate, blocked }

/// The inspection-only classification both the startup admission and the
/// background probe take, before any PIN or seed is touched.
enum _StoreKind {
  freshInstall,
  modernStore,
  legacyStore,
  missingStore,
  ambiguousStore,
}

_StoreKind _kindOf(LegacyInspection inspection) => switch (inspection.format) {
  LegacyStoreFormat.empty when inspection.priorStoreHint =>
    _StoreKind.missingStore,
  LegacyStoreFormat.empty => _StoreKind.freshInstall,
  LegacyStoreFormat.gcm => _StoreKind.modernStore,
  LegacyStoreFormat.mixed ||
  LegacyStoreFormat.unknown => _StoreKind.ambiguousStore,
  LegacyStoreFormat.esp || LegacyStoreFormat.cbc => _StoreKind.legacyStore,
};

LegacyRescuePresence _presenceOf(_StoreKind kind) => switch (kind) {
  _StoreKind.freshInstall ||
  _StoreKind.modernStore => LegacyRescuePresence.normal,
  _StoreKind.legacyStore => LegacyRescuePresence.legacyCandidate,
  _StoreKind.missingStore ||
  _StoreKind.ambiguousStore => LegacyRescuePresence.blocked,
};

/// Answers, from any engine and without opening a historical seed, whether this device still holds a previous install's seeds.
///
/// It is the background-safe probe, not a rescue: it calls the native inspection only.
/// It never prepares, never reads or compares the historical PIN, and never decrypts a historical seed.
/// Authenticating an already-current GCM store produces temporary plaintext bytes that are cleared without being converted to text or delivered to Dart.
/// The probe starts no attempt budget, so it is safe in a WorkManager engine while the foreground owns the store.
/// A [LegacyRescuePresence.legacyCandidate] means the foreground `LegacyRescue` is the only thing that may read them; this probe says nothing about them beyond that.
/// A failed inspection is a [LegacyRescueFailure] — never [LegacyRescuePresence.normal].
final class LegacyRescueProbe {
  const LegacyRescueProbe._();

  /// Classifies the previous install's storage, read-only.
  static Future<Result<LegacyRescuePresence, LegacyRescueFailure>> inspect() =>
      inspectWith(const MethodChannelLegacyRescueTransport());

  /// The seam the package's own tests use. Not part of the capability.
  @internal
  static Future<Result<LegacyRescuePresence, LegacyRescueFailure>> inspectWith(
    LegacyRescueTransport transport,
  ) async {
    final inspection = await LegacyRescueRepository(transport).inspect();
    return switch (inspection) {
      Err(:final failure) => Err(failure),
      Ok(:final value) => Ok(_presenceOf(_kindOf(value))),
    };
  }
}

/// The terminal legacy rescue: read the previous install's recovery phrases,
/// and nothing else.
///
/// It is not an inventory session. It never unlocks, signs or writes a secret,
/// it never migrates an encrypted value, and the modern store is untouched.
/// The historical PIN, if there is one, is compared inside the native plugin;
/// it never reaches Dart, and a reveal that does not submit it is refused.
///
/// Close it when the terminal flow ends. Closing revokes the native preparation
/// and the handles this rescue handed out stop being current.
final class LegacyRescue {
  final LegacyRescueRepository _repository;
  final LegacySeedScope _scope = LegacySeedScope();
  LegacyRescueState _state;
  int _generation = 0;
  bool _closed = false;

  /// Whether the engine confirmed its preparation is gone. `_closed` is the
  /// local revocation, which never waits on the native side; this is the native one.
  bool _revoked = false;

  LegacyRescue._(this._repository, this._state);

  /// Inspects the previous install's storage and admits the rescue only when
  /// it is unambiguous.
  ///
  /// An empty store with no trace of a previous install, or a store in the
  /// current format, is [LegacyRescueNotApplicable] — the normal flow owns
  /// those. Everything ambiguous is [LegacyRescueBlocked]; everything
  /// unreadable is a failure, and retryable. Nothing here is destructive.
  ///
  /// [cancellation] is the caller's hold on this attempt. A cancelled open
  /// hands back no rescue: one it had already prepared is closed before it is
  /// returned, so a screen that went away never keeps a live session.
  static Future<Result<LegacyRescueAdmission, LegacyRescueFailure>> open({
    LegacyRescueCancellation? cancellation,
  }) => openWith(
    const MethodChannelLegacyRescueTransport(),
    cancellation: cancellation,
  );

  /// The seam the package's own tests use. Not part of the capability.
  @internal
  static Future<Result<LegacyRescueAdmission, LegacyRescueFailure>> openWith(
    LegacyRescueTransport transport, {
    LegacyRescueCancellation? cancellation,
  }) => _LegacyRescueOpening(transport, cancellation)._admission;

  /// Whether a PIN is configured, how many seeds exist, and how long the
  /// historical attempt budget still refuses a comparison.
  LegacyRescueState get state => _state;

  /// Submits the historical PIN and returns the recovery phrases it protects.
  ///
  /// A wrong PIN is counted inside the persistent attempt budget, which
  /// survives a restart; a correct one is only recorded after the comparison
  /// accepted it. A locked budget refuses without comparing the guess. When the
  /// previous install had no PIN, the phrases are returned without a
  /// comparison.
  ///
  /// Every call needs the PIN again: there is no grant to replay. Each returned
  /// handle is bound to this rescue and stops rendering once it closes.
  @useResult
  Future<Result<List<LegacySeed>, LegacyRescueFailure>> reveal(
    String pin,
  ) async {
    if (_closed) return const Err(LegacyRescueNotAuthorizedFailure());
    if (_state.pinRequired && (pin.isEmpty || pin.length > 128)) {
      // Refused before the comparison: an impossible guess must not spend a
      // counted attempt.
      return const Err(LegacyPinRejectedFailure());
    }
    final generation = ++_generation;
    final result = await _repository.reveal(
      pin,
      expectedCount: _state.seedCount,
      scope: _scope,
    );
    if (_closed || generation != _generation) {
      // A newer reveal or a close won the race: this call's answer is dropped
      // and never handed to the screen.
      return const Err(LegacyRescueNotAuthorizedFailure());
    }
    return switch (result) {
      Err(:final failure) => Err(_recorded(failure)),
      Ok(:final value) => Ok(_accepted(value)),
    };
  }

  /// Keeps the reported cooldown in step with the native budget, so a screen
  /// that rebuilds from [state] does not show a stale zero.
  LegacyRescueFailure _recorded(LegacyRescueFailure failure) {
    if (failure case LegacyPinLockedFailure(:final retryAfter)) {
      _state = LegacyRescueState(
        pinRequired: _state.pinRequired,
        seedCount: _state.seedCount,
        retryAfter: retryAfter,
      );
    }
    return failure;
  }

  List<LegacySeed> _accepted(List<LegacySeed> seeds) {
    _state = LegacyRescueState(
      pinRequired: _state.pinRequired,
      seedCount: _state.seedCount,
      retryAfter: Duration.zero,
    );
    return seeds;
  }

  /// Revokes the native preparation and this rescue's scope.
  ///
  /// The local revocation always happens on the first call, so no handle stays
  /// current even when the native side refuses. A native `lock` that failed is
  /// attempted again by a later call: the rescue is not reported as closed
  /// while its engine still holds a preparation.
  @useResult
  Future<Result<void, LegacyRescueFailure>> close() async {
    if (_revoked) return const Ok(null);
    if (!_closed) {
      _closed = true;
      _generation++;
      _scope.revoke();
    }
    final result = await _repository.lock();
    if (result case Ok()) _revoked = true;
    return result;
  }
}

/// The caller's hold on one [LegacyRescue.open].
///
/// Create the token, pass it to [LegacyRescue.open], and cancel it when the
/// screen goes away. Cancelling an open that has not produced a rescue stops it
/// before it hands one back; cancelling one that already produced a rescue
/// closes that rescue, so a caller who cancelled never keeps a session it no
/// longer drives.
///
/// One token belongs to one attempt; a later open needs a new one.
final class LegacyRescueCancellation {
  _LegacyRescueOpening? _opening;
  bool _cancelled = false;

  /// Whether an open this token was given to has already been stopped.
  bool get isCancelled => _cancelled;

  /// Stops the open registered on this token. Idempotent.
  ///
  /// It returns once this opening's rescue, if it had one, is closed on the
  /// engine. Cancelling a token with no open touches no engine.
  @useResult
  Future<Result<void, LegacyRescueFailure>> cancel() {
    _cancelled = true;
    final opening = _opening;
    if (opening == null) {
      return Future.value(const Ok<void, LegacyRescueFailure>(null));
    }
    return opening.cancel();
  }
}

/// One in-flight admission over one engine.
///
/// It never reserves the engine: a preparation holds only the historical
/// attempt budget, so a cancelled opening has no session to revoke unless it
/// already handed a rescue back.
final class _LegacyRescueOpening {
  final LegacyRescueRepository _repository;

  late final Future<Result<LegacyRescueAdmission, LegacyRescueFailure>>
  _admission;

  /// The rescue this opening handed back, until a caller closes it. A cancel
  /// that lands before the caller adopted it revokes that rescue's session too.
  LegacyRescue? _produced;

  /// Whether this opening was stopped. It is checked before the store is
  /// prepared and again before a preparation is adopted.
  bool _cancelled = false;

  /// The cancel attempt in flight. A failed one is cleared, so the next call
  /// asks the engine for the lock again.
  Future<Result<void, LegacyRescueFailure>>? _cancelling;

  _LegacyRescueOpening(
    LegacyRescueTransport transport,
    LegacyRescueCancellation? cancellation,
  ) : _repository = LegacyRescueRepository(transport) {
    if (cancellation case final token?) {
      if (token._cancelled) {
        // Cancelled before this open existed: it never inspects the store.
        _cancelled = true;
      } else {
        token._opening = this;
      }
    }
    _admission = _run();
  }

  Future<Result<LegacyRescueAdmission, LegacyRescueFailure>> _run() async {
    if (_cancelled) return const Err(LegacyRescueUnavailableFailure());
    final inspection = await _repository.inspect();
    switch (inspection) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        final kind = _kindOf(value);
        if (kind != _StoreKind.legacyStore) return Ok(_classified(kind));
        if (_cancelled) return const Err(LegacyRescueUnavailableFailure());
        switch (await _repository.prepare()) {
          // A zero-seed store is refused before any rescue exists; the opening
          // is not a failed read, it is an unreadable previous install.
          case Err(:final failure):
            return Err(failure);
          case Ok(:final value):
            final rescue = LegacyRescue._(
              _repository,
              LegacyRescueState(
                pinRequired: value.pinRequired,
                seedCount: value.seedCount,
                retryAfter: value.retryAfter,
              ),
            );
            if (_cancelled) {
              // The caller went away while the store was being prepared: the
              // session is closed instead of being handed to a screen that will
              // never end it.
              final _ = await rescue.close();
              return const Err(LegacyRescueUnavailableFailure());
            }
            _produced = rescue;
            return Ok(LegacyRescueReady(rescue));
        }
    }
  }

  static LegacyRescueAdmission _classified(_StoreKind kind) => switch (kind) {
    _StoreKind.freshInstall => const LegacyRescueNotApplicable(
      LegacyRescueNotApplicableReason.freshInstall,
    ),
    _StoreKind.modernStore => const LegacyRescueNotApplicable(
      LegacyRescueNotApplicableReason.modernStore,
    ),
    _StoreKind.missingStore => const LegacyRescueBlocked(
      LegacyRescueBlockedReason.storeMissing,
    ),
    _StoreKind.ambiguousStore => const LegacyRescueBlocked(
      LegacyRescueBlockedReason.storeAmbiguous,
    ),
    // Only a legacy store is admitted; the callers above never reach here.
    _StoreKind.legacyStore => const LegacyRescueBlocked(
      LegacyRescueBlockedReason.storeAmbiguous,
    ),
  };

  Future<Result<void, LegacyRescueFailure>> cancel() {
    _cancelled = true;
    final running = _cancelling;
    if (running != null) return running;
    return _cancelling = _cancelAttempt();
  }

  Future<Result<void, LegacyRescueFailure>> _cancelAttempt() async {
    final produced = _produced;
    if (produced == null) {
      // No rescue was handed back, so no session exists on the engine. The
      // opening is still stopped before it adopts one.
      return const Ok(null);
    }
    _produced = null;
    final closed = await produced.close();
    if (closed case Err()) _cancelling = null;
    return closed;
  }
}

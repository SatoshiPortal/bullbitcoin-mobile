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
/// delete instruction. Offer retry and support.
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
/// flow owns it. [legacyCandidate] is a store filed under one of the two
/// historical ciphers, which only the foreground rescue may read.
/// [blocked] is surviving data without a readable store, or cipher layouts this
/// build cannot own: neither a restore offer nor a delete.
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
/// The probe mints no grant and starts no attempt budget, so it is safe in a WorkManager engine while the foreground owns the store.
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
/// it never reaches Dart. Authorization is a per-engine native grant plus this
/// object's own disposable [SessionAuthority], so no other engine can replay
/// it and the inventory authority is never involved.
///
/// Close it when the terminal flow ends. Closing revokes the native grant and
/// the local token; handles already handed out stop being current.
final class LegacyRescue {
  static const _view = 'legacy rescue';

  /// The one owner of each engine, by the transport that speaks to it.
  ///
  /// An entry exists from the moment an open reserves the engine (the opening
  /// that owns it) until the engine confirms that owner's lock: the opening
  /// becomes the rescue it hands back, and that rescue keeps the entry until
  /// its close is confirmed. One engine holds one grant, so a second open must
  /// not prepare over the first owner's ticket, a cancelled opening must keep
  /// its reservation until its lock is confirmed, and a close the engine has
  /// not confirmed must not free the engine for a second owner. The package's
  /// own entry points use one canonical const transport, so they always key the
  /// same channel. The map compares transports by identity, so an overridden
  /// `==` cannot make two channels share one owner; identity is still not proof
  /// of which engine a channel reaches.
  static final Map<LegacyRescueTransport, _EngineOwnership> _owners =
      Map<LegacyRescueTransport, _EngineOwnership>.identity();

  final LegacyRescueTransport _transport;
  final LegacyRescueRepository _repository;
  final SessionAuthority _authority = SessionAuthority();
  SessionToken? _token;
  String? _grant;
  LegacyRescueState _state;
  int _generation = 0;
  bool _closed = false;

  /// Whether the engine confirmed the grant is gone. `_closed` is the local
  /// revocation, which never waits on the native side; this is the native one.
  bool _revoked = false;

  LegacyRescue._(this._transport, this._repository, this._state);

  /// Inspects the previous install's storage and admits the rescue only when
  /// it is unambiguous.
  ///
  /// An empty store with no trace of a previous install, or a store in the
  /// current format, is [LegacyRescueNotApplicable] — the normal flow owns
  /// those. Everything ambiguous is [LegacyRescueBlocked]; everything
  /// unreadable is a failure, and retryable. Nothing here is destructive.
  ///
  /// [cancellation] is the caller's hold on this attempt. An open reserves its
  /// engine before a rescue exists, so a caller whose screen goes away during
  /// the classification has nothing to close: it cancels the token instead,
  /// and the open is stopped before its preparation, or locked on its own
  /// engine when its preparation was already submitted.
  static Future<Result<LegacyRescueAdmission, LegacyRescueFailure>> open({
    LegacyRescueCancellation? cancellation,
  }) => openWith(
    const MethodChannelLegacyRescueTransport(),
    cancellation: cancellation,
  );

  /// The seam the package's own tests use. Not part of the capability.
  ///
  /// One owner holds an engine at a time: a second open on the same engine is
  /// [LegacyRescueInUseFailure] and touches nothing.
  @internal
  static Future<Result<LegacyRescueAdmission, LegacyRescueFailure>> openWith(
    LegacyRescueTransport transport, {
    LegacyRescueCancellation? cancellation,
  }) => _LegacyRescueOpening(transport, cancellation)._admission;

  /// Whether a PIN is configured, how many seeds exist, and how long the
  /// historical attempt budget still refuses a comparison.
  LegacyRescueState get state => _state;

  /// Submits the historical PIN and authorizes this rescue.
  ///
  /// A wrong PIN is counted inside the persistent attempt budget, which
  /// survives a restart; a correct one is only recorded after the comparison
  /// accepted it. A locked budget refuses without comparing the guess. When
  /// the previous install had no PIN, this authorizes immediately.
  @useResult
  Future<Result<LegacyRescueState, LegacyRescueFailure>> authorize(
    String pin,
  ) async {
    if (_closed) return const Err(LegacyRescueNotAuthorizedFailure());
    if (_state.pinRequired && (pin.isEmpty || pin.length > 128)) {
      // Refused before the comparison: an impossible guess must not spend a
      // counted attempt.
      return const Err(LegacyPinRejectedFailure());
    }
    final generation = ++_generation;
    final result = await _repository.authorize(pin);
    if (_closed || generation != _generation) {
      // A newer authorization or a close won the race. This call's grant is
      // dropped, never stored: the native side keeps one grant per engine, and
      // revoking it here would destroy the session that just won the race.
      return const Err(LegacyRescueNotAuthorizedFailure());
    }
    return switch (result) {
      Err(:final failure) => Err(_recorded(failure)),
      Ok(:final value) => switch (value.grant) {
        null => const Err(LegacyRescueNotAuthorizedFailure()),
        final grant => Ok(_granted(grant)),
      },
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

  LegacyRescueState _granted(String grant) {
    _grant = grant;
    _token = _authority.grant(_view);
    return _state = LegacyRescueState(
      pinRequired: _state.pinRequired,
      seedCount: _state.seedCount,
      retryAfter: Duration.zero,
    );
  }

  /// The previous install's seed inventory, after authorization.
  ///
  /// One entry per seed `prepare` reported: a readable seed is a [LegacySeed],
  /// and a value this rescue cannot honour is an [UnreadableLegacySeed] that
  /// names its fingerprint and keeps nothing else — one bad wallet never hides
  /// the others. Every stored value is authenticated and checked against its
  /// fingerprint first. A store that no longer holds the prepared number of
  /// seeds, or two names that resolve to one fingerprint, returns a failure
  /// instead of a partial list. Each handle is bound to this rescue: once it
  /// closes, a handle is no longer current.
  @useResult
  Future<Result<List<LegacySeedEntry>, LegacyRescueFailure>> read() async {
    final token = _token;
    final grant = _grant;
    if (_closed || token == null || grant == null) {
      return const Err(LegacyRescueNotAuthorizedFailure());
    }
    final result = await _repository.readSeeds(
      grant,
      SessionScope(_authority, token),
      _state.seedCount,
    );
    // A lock that landed while the native read was running invalidates it.
    if (!_authority.isCurrent(token)) {
      return const Err(LegacyRescueNotAuthorizedFailure());
    }
    return result;
  }

  /// Revokes the native grant and this rescue's token.
  ///
  /// The local revocation always happens on the first call, so no handle stays
  /// current even when the native side refuses. A native `lock` that failed is
  /// attempted again by a later call: the rescue is not reported as closed
  /// while its engine still holds a grant.
  @useResult
  Future<Result<void, LegacyRescueFailure>> close() async {
    if (_revoked) return const Ok(null);
    if (!_closed) {
      _closed = true;
      _generation++;
      _grant = null;
      _token = null;
      _authority.revoke();
    }
    final result = await _repository.lock();
    if (result case Ok()) {
      _revoked = true;
      // The engine's grant is confirmed gone, so the next open may own it. Only
      // this rescue releases its own entry: a close that lands after another
      // owner exists cannot free that owner's engine.
      final owner = _owners[_transport];
      if (owner is _RescueOwnership && identical(owner.rescue, this)) {
        _owners.remove(_transport);
      }
    }
    return result;
  }
}

/// The caller's hold on one [LegacyRescue.open].
///
/// An open reserves its engine before any rescue exists, so the caller has
/// nothing to close while the attempt is in flight: create the token, pass it
/// to [LegacyRescue.open], and cancel it when the screen goes away. Cancelling
/// stops the opening before it prepares the store, and locks a preparation it
/// already submitted on its own engine, so no queued or running read of the
/// previous install's PIN state continues in the background.
///
/// One token belongs to one attempt; a later open needs a new one.
final class LegacyRescueCancellation {
  _LegacyRescueOpening? _opening;
  bool _cancelled = false;

  /// Whether an open this token was given to has already been stopped.
  bool get isCancelled => _cancelled;

  /// Stops the open registered on this token.
  ///
  /// Idempotent. It returns once nothing this opening started on the engine can
  /// still run: the admission has settled and, when a preparation may have been
  /// submitted, that same engine confirmed the lock. A lock the engine refused
  /// keeps the engine reserved and is attempted again by the next call. A
  /// cancel that lands after the rescue was handed back closes that rescue, so
  /// a caller who cancelled never keeps a grant it no longer drives. Cancelling
  /// a token with no open touches no engine.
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
/// It owns the engine from the moment it reserves it until the admission has
/// settled and, when a cancel landed after its preparation was submitted, until
/// that engine confirmed the lock. A preparation that settles after such a
/// cancel is never adopted: the answer belongs to an engine this opening no
/// longer owns.
final class _LegacyRescueOpening {
  final LegacyRescueTransport _transport;
  final LegacyRescueRepository _repository;
  final Completer<void> _settled = Completer<void>();

  late final Future<Result<LegacyRescueAdmission, LegacyRescueFailure>>
  _admission;

  /// The rescue this opening handed back, until a caller closes it. A cancel
  /// that lands before the caller adopted it revokes that rescue's grant too.
  LegacyRescue? _produced;

  /// Whether this opening holds an entry in [LegacyRescue._owners].
  bool _reserved = false;

  /// Whether this opening was stopped. It is checked before a preparation is
  /// submitted and again before that preparation is adopted.
  bool _cancelled = false;

  /// Whether a preparation may exist on the engine. It is set before the call
  /// is submitted, so a cancel that lands while the read runs still locks.
  bool _prepared = false;

  /// Whether the engine confirmed this opening's lock.
  bool _locked = false;

  /// The cancel attempt in flight. A failed one is cleared, so the next call
  /// asks the engine for the lock again.
  Future<Result<void, LegacyRescueFailure>>? _cancelling;

  _LegacyRescueOpening(
    LegacyRescueTransport transport,
    LegacyRescueCancellation? cancellation,
  ) : _transport = transport,
      _repository = LegacyRescueRepository(transport) {
    if (cancellation case final token?) {
      if (token._cancelled) {
        // Cancelled before this open existed: it never reserves the engine.
        _cancelled = true;
      } else {
        token._opening = this;
      }
    }
    _admission = _run();
  }

  Future<Result<LegacyRescueAdmission, LegacyRescueFailure>> _run() async {
    if (_cancelled) return const Err(LegacyRescueUnavailableFailure());
    final owners = LegacyRescue._owners;
    if (owners.containsKey(_transport)) {
      // A live owner already holds this engine's ticket: preparing here would
      // replace it, and this opening's cancel would revoke it.
      return const Err(LegacyRescueInUseFailure());
    }
    owners[_transport] = _OpeningOwnership(this);
    _reserved = true;
    try {
      final inspection = await _repository.inspect();
      return switch (inspection) {
        Err(:final failure) => Err(failure),
        Ok(:final value) => switch (_kindOf(value)) {
          _StoreKind.legacyStore when _cancelled => const Err(
            LegacyRescueUnavailableFailure(),
          ),
          _StoreKind.legacyStore => await _admit(),
          _StoreKind.freshInstall => const Ok(
            LegacyRescueNotApplicable(
              LegacyRescueNotApplicableReason.freshInstall,
            ),
          ),
          _StoreKind.modernStore => const Ok(
            LegacyRescueNotApplicable(
              LegacyRescueNotApplicableReason.modernStore,
            ),
          ),
          _StoreKind.missingStore => const Ok(
            LegacyRescueBlocked(LegacyRescueBlockedReason.storeMissing),
          ),
          _StoreKind.ambiguousStore => const Ok(
            LegacyRescueBlocked(LegacyRescueBlockedReason.storeAmbiguous),
          ),
        },
      };
    } finally {
      // Everything this opening submitted has settled here. The reservation is
      // released unless a cancelled preparation still owes the engine a lock.
      _settled.complete();
      _release();
    }
  }

  Future<Result<LegacyRescueAdmission, LegacyRescueFailure>> _admit() async {
    // Set before the call is submitted: a cancel that lands while the native
    // read runs must lock the ticket the engine already holds.
    _prepared = true;
    final prepared = await _repository.prepare();
    if (_cancelled) {
      // The ticket this preparation took was revoked while it read. Its answer
      // is not this engine's any more, so no rescue is built from it.
      return const Err(LegacyRescueUnavailableFailure());
    }
    return switch (prepared) {
      // A zero-seed store is refused before any rescue or native grant exists;
      // the opening's reservation is released as it settles.
      Err(:final failure) => Err(failure),
      Ok(:final value) => _ready(value),
    };
  }

  Result<LegacyRescueAdmission, LegacyRescueFailure> _ready(
    LegacyPreparation value,
  ) {
    final rescue = LegacyRescue._(
      _transport,
      _repository,
      LegacyRescueState(
        pinRequired: value.pinRequired,
        seedCount: value.seedCount,
        retryAfter: value.retryAfter,
      ),
    );
    // The reservation becomes the rescue's: the engine is owned until that
    // rescue's close is confirmed.
    _reserved = false;
    _produced = rescue;
    LegacyRescue._owners[_transport] = _RescueOwnership(rescue);
    return Ok(LegacyRescueReady(rescue));
  }

  Future<Result<void, LegacyRescueFailure>> cancel() {
    _cancelled = true;
    final running = _cancelling;
    if (running != null) return running;
    return _cancelling = _cancelAttempt();
  }

  Future<Result<void, LegacyRescueFailure>> _cancelAttempt() async {
    if (!_reserved) {
      final produced = _produced;
      if (produced == null) {
        // Either this opening never owned the engine, or it released it after
        // its lock was confirmed: there is nothing left to revoke.
        return const Ok(null);
      }
      // The admission settled before its caller adopted the rescue. The grant
      // this opening minted is revoked here, so a late cancel never leaves a
      // ticket live on an engine the next open is told it may own.
      final closed = await produced.close();
      if (closed case Ok()) {
        _produced = null;
      } else {
        _cancelling = null;
      }
      return closed;
    }
    if (!_prepared) {
      // No preparation was ever submitted, so no ticket exists: there is no
      // native state to revoke, and no lock is sent to an engine the next open
      // will own. The opening is still stopped before it prepares anything.
      _release();
      return const Ok(null);
    }
    // A preparation may be queued or running on this engine: the lock goes out
    // now, on this opening's own transport, so it interrupts that read instead
    // of waiting behind it. The reservation is kept until the preparation has
    // settled and the engine confirms the lock, so a later admission cannot be
    // reached by this cancelled opening's ticket.
    final result = await _repository.lock();
    if (result case Err()) {
      // Unconfirmed: nothing is free, and the next call asks again.
      _cancelling = null;
      return result;
    }
    await _settled.future;
    _locked = true;
    _release();
    return result;
  }

  /// Releases the engine once this opening owes it nothing.
  ///
  /// A cancelled opening that may have submitted a preparation keeps its
  /// reservation until its lock is confirmed, and one that handed a rescue back
  /// keeps the entry through that rescue.
  void _release() {
    if (!_reserved) return;
    if (_cancelled && _prepared && !_locked) return;
    _reserved = false;
    final owner = LegacyRescue._owners[_transport];
    if (owner is _OpeningOwnership && identical(owner.opening, this)) {
      LegacyRescue._owners.remove(_transport);
    }
  }
}

/// Who holds one engine: the opening that reserved it, or the rescue it
/// produced, which keeps the entry until its close is confirmed.
sealed class _EngineOwnership {
  const _EngineOwnership();
}

final class _OpeningOwnership extends _EngineOwnership {
  final _LegacyRescueOpening opening;

  const _OpeningOwnership(this.opening);
}

final class _RescueOwnership extends _EngineOwnership {
  final LegacyRescue rescue;

  const _RescueOwnership(this.rescue);
}

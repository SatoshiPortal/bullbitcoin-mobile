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

  /// The rescue that owns each engine, by the transport that speaks to it.
  ///
  /// An entry exists from the moment an open starts (`null` until a rescue is
  /// handed back) until that rescue's close is confirmed on the engine. One
  /// engine holds one grant, so a second open must not prepare over the first
  /// session's grant, and a close the engine has not confirmed must not free
  /// the engine for a second owner. The package's own entry points use one
  /// canonical const transport, so they always key the same channel. The map
  /// compares transports by identity, so an overridden `==` cannot make two
  /// channels share one owner; identity is still not proof of which engine a
  /// channel reaches.
  static final Map<LegacyRescueTransport, LegacyRescue?> _owners =
      Map<LegacyRescueTransport, LegacyRescue?>.identity();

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
  /// [isCancelled] lets a caller whose screen was revoked while the inspection
  /// was suspended stop before the store is prepared.
  static Future<Result<LegacyRescueAdmission, LegacyRescueFailure>> open({
    bool Function()? isCancelled,
  }) => openWith(
    const MethodChannelLegacyRescueTransport(),
    isCancelled: isCancelled,
  );

  /// The seam the package's own tests use. Not part of the capability.
  ///
  /// One rescue owns an engine at a time: a second open on the same engine is
  /// [LegacyRescueInUseFailure] and touches nothing. [isCancelled] is checked
  /// after the awaited inspection and before the store is prepared, so a
  /// caller whose screen was revoked while the classification was suspended
  /// gets [LegacyRescueUnavailableFailure] and no PIN state is initialized for
  /// a session nobody owns.
  @internal
  static Future<Result<LegacyRescueAdmission, LegacyRescueFailure>> openWith(
    LegacyRescueTransport transport, {
    bool Function()? isCancelled,
  }) async {
    if (_owners.containsKey(transport)) {
      // A live rescue already holds this engine's grant: preparing here would
      // replace it, and this session's close would revoke it.
      return const Err(LegacyRescueInUseFailure());
    }
    _owners[transport] = null;
    try {
      final repository = LegacyRescueRepository(transport);
      final inspection = await repository.inspect();
      return switch (inspection) {
        Err(:final failure) => Err(failure),
        Ok(:final value) => switch (_kindOf(value)) {
          _StoreKind.legacyStore when isCancelled?.call() ?? false => const Err(
            LegacyRescueUnavailableFailure(),
          ),
          _StoreKind.legacyStore => await _admit(transport, repository),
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
      // Every terminal path that did not hand a rescue back releases the
      // engine: a failure, a blocked classification, a cancellation. A rescue
      // releases its own entry only once its close is confirmed.
      if (_owners[transport] == null) _owners.remove(transport);
    }
  }

  static Future<Result<LegacyRescueAdmission, LegacyRescueFailure>> _admit(
    LegacyRescueTransport transport,
    LegacyRescueRepository repository,
  ) async {
    final prepared = await repository.prepare();
    return switch (prepared) {
      // A zero-seed store is refused before any rescue or native grant exists;
      // the caller's reservation is released by `openWith`.
      Err(:final failure) => Err(failure),
      Ok(:final value) => _ready(transport, repository, value),
    };
  }

  static Result<LegacyRescueAdmission, LegacyRescueFailure> _ready(
    LegacyRescueTransport transport,
    LegacyRescueRepository repository,
    LegacyPreparation value,
  ) {
    final rescue = LegacyRescue._(
      transport,
      repository,
      LegacyRescueState(
        pinRequired: value.pinRequired,
        seedCount: value.seedCount,
        retryAfter: value.retryAfter,
      ),
    );
    _owners[transport] = rescue;
    return Ok(LegacyRescueReady(rescue));
  }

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
      if (identical(_owners[_transport], this)) _owners.remove(_transport);
    }
    return result;
  }
}

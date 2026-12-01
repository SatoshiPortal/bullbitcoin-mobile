import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart' as secrets;
import 'package:startup/src/data/legacy_rescue_serial_queue.dart';
import 'package:startup/src/domain/app_startup_failure.dart';
import 'package:startup/src/domain/legacy_rescue_ports.dart';

/// Opens the terminal rescue over the engine that owns the previous install's
/// storage. Production uses [secrets.LegacyRescue.open]; tests inject the
/// package's transport seam.
///
/// [cancellation] is the session's own hold on the attempt: the opener stops
/// before it prepares the store when this token is cancelled during the
/// classification, and locks a preparation it already submitted on the
/// opening's own engine. A session this adapter revoked therefore leaves no
/// reading of the historical PIN state running in the background.
typedef LegacyRescueOpener =
    Future<Result<secrets.LegacyRescueAdmission, secrets.LegacyRescueFailure>>
    Function({secrets.LegacyRescueCancellation? cancellation});

/// What the adapter keeps of one read entry: nothing that can decrypt it.
///
/// The material stays in the frame that read it; this projection is all that
/// outlives that frame.
typedef _EntryMetadata = ({bool readable, LegacyRescueRecoveryKind? recovery});

/// The real [LegacyRescuePort]: one native rescue session, serialized.
///
/// It owns every lifecycle decision the native capability leaves to its caller:
/// it opens once for the initial admission, reuses that same rescue for later
/// physical inspections after authorization, and physically reopens a store
/// that was prepared but never read, because confirming that one from the
/// admission metadata would never touch it. A revoked session clears its local
/// state synchronously, so a stale completion can never repopulate the cache or
/// authorize the screen.
///
/// Only safe values leave this class. Wallet references are locally allocated
/// ordinals, never fingerprints; failures are this feature's own family; the
/// one secret handle is a sealed wrapper the feature's viewer alone renders.
final class LegacyRescueAdapter implements LegacyRescuePort {
  final LegacyRescueOpener _open;
  final LegacyRescueSerialQueue _queue = LegacyRescueSerialQueue();

  secrets.LegacyRescue? _session;

  /// The opening this adapter started and no rescue has answered yet. It holds
  /// the engine's reservation, so a revoke must end it there: its token locks a
  /// preparation that was already submitted.
  secrets.LegacyRescueCancellation? _opening;

  /// A rescue whose native `lock` was not confirmed. It is retried before any
  /// new rescue opens, so one plugin engine never holds two live grants.
  secrets.LegacyRescue? _retired;

  /// An opening whose native `lock` was not confirmed. Also retried before any
  /// new rescue opens: its preparation may still be able to run on that engine.
  secrets.LegacyRescueCancellation? _retiredOpening;

  /// The native close of a detached rescue. It starts as soon as [revoke] is
  /// called, so the `lock` is sent while a suspended read may still be running,
  /// and every later open waits for its confirmation before touching the
  /// engine again.
  Future<Result<void, LegacyRescueFailure>>? _closing;

  bool _authorized = false;
  bool? _pinRequired;
  int? _expectedSeedCount;
  Duration _pinLockout = Duration.zero;
  List<LegacyRescueWalletRef> _refs = const [];

  /// The safe projection of the last validated read: whether each entry is
  /// readable and, when it is, its safe recovery kind. The entries themselves
  /// are never kept. Each one holds the words, passphrase or bytes of a
  /// wallet, so retaining the inventory would leave every wallet the user has
  /// not opened in memory until the session ends.
  List<_EntryMetadata> _inventory = const [];

  List<String>? _actualFingerprints;
  int _generation = 0;

  LegacyRescueAdapter({LegacyRescueOpener? open})
    : _open = open ?? secrets.LegacyRescue.open;

  // Every public request captures the generation when it is *submitted*, not
  // when its queued body starts. A request that waits behind a suspended native
  // read while [revoke] ends the session must not adopt the newer generation
  // and reopen, authorize or read the store in the background.

  @override
  Future<Result<LegacyRescueAdmission, LegacyRescueFailure>> inspect() {
    final generation = _generation;
    return _queue.run(() => _inspect(generation));
  }

  @override
  Future<Result<void, LegacyRescueFailure>> authorize(String pin) {
    final generation = _generation;
    return _queue.run(() => _authorize(pin, generation));
  }

  @override
  Future<Result<LegacyRescueSecret, LegacyRescueFailure>> readSecret(
    LegacyRescueWalletRef wallet,
  ) {
    final generation = _generation;
    return _queue.run(() => _readSecret(wallet, generation));
  }

  @override
  Future<Result<void, LegacyRescueFailure>> revoke() {
    // The local session ends now, before the native close, so a wrapper already
    // handed out stops being current and a read still in flight cannot write
    // the cache or mark anything authorized when it settles. The close is not
    // queued behind that read: its `lock` must interrupt the read, so it starts
    // here and the next open waits on [_closing].
    final opening = _opening;
    final detached = _detach();
    if (opening != null) {
      // No rescue exists yet: the opening itself owns the engine's
      // reservation. Cancelling it locks a preparation that was already
      // submitted, on the same engine, while nothing else can open over it.
      final closing = _cancelOpening(opening);
      _closing = closing;
      return closing;
    }
    if (detached == null) {
      return _closing ??
          Future.value(const Ok<void, LegacyRescueFailure>(null));
    }
    final closing = _close(detached);
    _closing = closing;
    return closing;
  }

  Future<Result<LegacyRescueAdmission, LegacyRescueFailure>> _inspect(
    int generation,
  ) async {
    if (generation != _generation) {
      // The session that submitted this re-inspection ended before its turn:
      // nothing native may run for it, and the older inventory it was meant to
      // confirm is no longer the one this adapter holds.
      return const Err(LegacyRescueStoreAmbiguousFailure());
    }
    final prepared = _session;
    if (prepared != null && !_authorized) {
      // The store was prepared but never read: everything this adapter holds
      // for it is the metadata of its admission, and the labels a re-check
      // recaptures do not read the keystore. Confirming such a store must read
      // it physically, so its session is detached and the store opened again
      // through the path a revoked session already takes. The close is
      // published before the reopen, which therefore waits for its
      // confirmation, retries an unconfirmed one, and lets a second lock stop
      // the new preparation instead of opening over a live grant.
      _session = null;
      _inventory = const [];
      _closing = _close(prepared);
    }
    if (_session == null) {
      // An expected inventory exists only after a previous admission, so this
      // is a re-inspection — after a revoked session, or of the prepared
      // session detached above — and not a first launch.
      final hadExpected = _pinRequired != null && _expectedSeedCount != null;
      final opened = await _openOnce(generation);
      if (generation != _generation) {
        if (opened case Ok(value: secrets.LegacyRescueReady(:final rescue))) {
          await _closeQuietly(rescue);
        }
        return const Err(LegacyRescueStoreAmbiguousFailure());
      }
      switch (opened) {
        case Err(:final failure):
          return Err(_admissionFailure(failure));
        case Ok(:final value):
          switch (value) {
            case secrets.LegacyRescueReady(:final rescue):
              if (rescue.state.seedCount == 0) {
                // A prepared store with no seed has nothing this rescue can
                // back up. It is not a ready screen with an empty list: the
                // gate would treat it as a backup view the user can never
                // leave, so it fails closed as an ambiguous store and the
                // native grant is not kept.
                await _closeQuietly(rescue);
                return const Err(LegacyRescueStoreAmbiguousFailure());
              }
              if (hadExpected && !_matchesExpected(rescue.state)) {
                // A different store is not the one this screen prepared.
                await _closeQuietly(rescue);
                return const Err(LegacyRescueStoreAmbiguousFailure());
              }
              _adopt(rescue);
              if (!hadExpected) return Ok(_ready(actual: false));
              if (_pinRequired == true) return Ok(_ready(actual: false));
              final authorized = await _authorizeCurrent('', generation);
              if (authorized case Err(:final failure)) return Err(failure);
              final read = await _readInventory(generation);
              if (read case Err(:final failure)) return Err(failure);
              return Ok(_ready(actual: true));
            case secrets.LegacyRescueBlocked(:final reason):
              return Ok(
                LegacyRescueBlocked(
                  reason == secrets.LegacyRescueBlockedReason.storeMissing
                      ? LegacyRescueBlockedCause.storeMissing
                      : LegacyRescueBlockedCause.storeAmbiguous,
                ),
              );
            case secrets.LegacyRescueNotApplicable(:final reason):
              if (hadExpected) {
                // A store this adapter already prepared cannot become a fresh
                // install or a current one: confirming it is not the normal
                // flow continuing, it is a store that is no longer the one
                // this screen prepared.
                return const Err(LegacyRescueStoreAmbiguousFailure());
              }
              return Ok(
                LegacyRescueNotApplicable(
                  reason == secrets.LegacyRescueNotApplicableReason.freshInstall
                      ? LegacyRescueNotApplicableReason.freshInstall
                      : LegacyRescueNotApplicableReason.modernStore,
                ),
              );
          }
      }
    }
    // Only an authorized session reaches this point: one that was prepared but
    // never read was physically reopened above, so its admission metadata can
    // no longer be confirmed without reading the store. Once authorized, a
    // physical inspection reads the existing rescue. Opening a second one would
    // mint another grant and make the opened cards' handles silently
    // non-current.
    final read = await _readInventory(generation);
    if (read case Err(:final failure)) return Err(failure);
    if (generation != _generation) {
      return const Err(LegacyRescueStoreAmbiguousFailure());
    }
    return Ok(_ready(actual: true));
  }

  Future<Result<void, LegacyRescueFailure>> _authorize(
    String pin,
    int generation,
  ) async {
    // Waited past the end of the session it was submitted in: the PIN is never
    // presented to a store this request no longer belongs to.
    if (generation != _generation) {
      return const Err(LegacyRescuePinUnavailableFailure());
    }
    if (_session == null) {
      if (_pinRequired == null || _expectedSeedCount == null) {
        // Nothing was ever prepared in this process: there is no expected
        // inventory to authorize against.
        return const Err(LegacyRescuePinUnavailableFailure());
      }
      final opened = await _openOnce(generation);
      if (generation != _generation) {
        if (opened case Ok(value: secrets.LegacyRescueReady(:final rescue))) {
          await _closeQuietly(rescue);
        }
        return const Err(LegacyRescuePinUnavailableFailure());
      }
      switch (opened) {
        case Err(:final failure):
          return Err(_admissionFailure(failure));
        case Ok(:final value):
          if (value is! secrets.LegacyRescueReady ||
              value.rescue.state.seedCount == 0 ||
              !_matchesExpected(value.rescue.state)) {
            if (value is secrets.LegacyRescueReady) {
              await _closeQuietly(value.rescue);
            }
            // A changed store is never authorized, even with the right PIN.
            return const Err(LegacyRescueStoreAmbiguousFailure());
          }
          _adopt(value.rescue);
      }
    }
    return _authorizeCurrent(pin, generation);
  }

  Future<Result<LegacyRescueSecret, LegacyRescueFailure>> _readSecret(
    LegacyRescueWalletRef wallet,
    int generation,
  ) async {
    if (generation != _generation) {
      // The request waited past the end of the session it was submitted in, so
      // it never reopens the store, authorizes itself or reads a seed.
      return const Err(LegacyRescuePinUnavailableFailure());
    }
    final ordinal = _refs.indexOf(wallet);
    if (ordinal < 0) return const Err(LegacyRescueStoreAmbiguousFailure());
    if (!_authorized) {
      final reestablished = await _reestablish(generation);
      if (reestablished case Err(:final failure)) return Err(failure);
    }
    if (generation != _generation) {
      return const Err(LegacyRescuePinUnavailableFailure());
    }
    // One whole read per request: it also refreshes a wallet whose entry could
    // not be read before, which is what its own retry action expects. Only this
    // wallet's entry is handed back; the read's other entries, with every
    // other wallet's material, become unreachable as soon as it returns.
    final read = await _readInventory(generation, wanted: ordinal);
    switch (read) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        if (generation != _generation) {
          return const Err(LegacyRescuePinUnavailableFailure());
        }
        return switch (value) {
          null => const Err(LegacyRescueStoreAmbiguousFailure()),
          secrets.UnreadableLegacySeed() => const Err(
            LegacyRescueSecretUnreadableFailure(),
          ),
          final secrets.LegacySeed seed => Ok(
            LegacyRescuedSeedSecret._(
              seed,
              () => _authorized && generation == _generation,
            ),
          ),
        };
    }
  }

  /// Reopens and authorizes an unprotected session after a revoke.
  ///
  /// A PIN-protected session is never guessed open with an empty PIN; only a
  /// store that reported no PIN is authorized without the user's input.
  Future<Result<void, LegacyRescueFailure>> _reestablish(int generation) async {
    final pinRequired = _pinRequired;
    if (pinRequired == null || pinRequired) {
      return const Err(LegacyRescuePinUnavailableFailure());
    }
    if (_session == null) {
      final opened = await _openOnce(generation);
      if (generation != _generation) {
        if (opened case Ok(value: secrets.LegacyRescueReady(:final rescue))) {
          await _closeQuietly(rescue);
        }
        return const Err(LegacyRescuePinUnavailableFailure());
      }
      switch (opened) {
        case Err(:final failure):
          return Err(_admissionFailure(failure));
        case Ok(:final value):
          if (value is! secrets.LegacyRescueReady ||
              value.rescue.state.seedCount == 0 ||
              !_matchesExpected(value.rescue.state) ||
              value.rescue.state.pinRequired) {
            if (value is secrets.LegacyRescueReady) {
              await _closeQuietly(value.rescue);
            }
            return const Err(LegacyRescueStoreAmbiguousFailure());
          }
          _adopt(value.rescue);
      }
    }
    return _authorizeCurrent('', generation);
  }

  Future<Result<void, LegacyRescueFailure>> _authorizeCurrent(
    String pin,
    int generation,
  ) async {
    final rescue = _session;
    if (rescue == null) return const Err(LegacyRescuePinUnavailableFailure());
    final result = await rescue.authorize(pin);
    if (generation != _generation || !identical(rescue, _session)) {
      // A newer authorization or a local revoke won the race; this result is
      // dropped and never stored.
      return const Err(LegacyRescuePinUnavailableFailure());
    }
    switch (result) {
      case Ok():
        _authorized = true;
        _inventory = const [];
        _pinLockout = Duration.zero;
        return const Ok<void, LegacyRescueFailure>(null);
      case Err(:final failure):
        final mapped = _authorizeFailure(failure);
        if (mapped is LegacyRescuePinLockedFailure) {
          _pinLockout = Duration(seconds: mapped.remainingSeconds);
        }
        return Err(mapped);
    }
  }

  /// Reads and validates the whole inventory, keeping only its safe projection.
  ///
  /// An authorization refresh reads everything and returns no entry. When
  /// [wanted] is given, that entry alone is returned: it is the seed of the
  /// wallet whose card asked for it, and it is the only material that leaves
  /// this call. Everything else is dropped here, so opening one wallet never
  /// leaves the others readable in memory.
  Future<Result<secrets.LegacySeedEntry?, LegacyRescueFailure>> _readInventory(
    int generation, {
    int? wanted,
  }) async {
    final rescue = _session;
    if (rescue == null || !_authorized) {
      return const Err(LegacyRescuePinUnavailableFailure());
    }
    final result = await rescue.read();
    if (generation != _generation ||
        !_authorized ||
        !identical(rescue, _session)) {
      return const Err(LegacyRescuePinUnavailableFailure());
    }
    switch (result) {
      case Err(:final failure):
        final mapped = _readFailure(failure);
        if (mapped is LegacyRescueStoreAmbiguousFailure) _invalidate();
        return Err(mapped);
      case Ok(:final value):
        final expected = _expectedSeedCount;
        if (expected == null || value.length != expected) {
          // The store no longer holds the prepared number of seeds. Nothing is
          // served as if it were complete.
          _invalidate();
          return const Err(LegacyRescueStoreAmbiguousFailure());
        }
        final fingerprints = [for (final entry in value) entry.fingerprint];
        final previous = _actualFingerprints;
        if (previous != null && !_sameOrder(previous, fingerprints)) {
          // Same count, different identities or order: the prepared inventory
          // is no longer the one this session saw. Fail closed, keep nothing.
          _invalidate();
          return const Err(LegacyRescueStoreAmbiguousFailure());
        }
        _actualFingerprints = fingerprints;
        _inventory = [
          for (final entry in value)
            (
              readable: entry is secrets.LegacySeed,
              recovery: _recoveryOf(entry),
            ),
        ];
        if (wanted == null || wanted < 0 || wanted >= value.length) {
          return const Ok<secrets.LegacySeedEntry?, LegacyRescueFailure>(null);
        }
        return Ok<secrets.LegacySeedEntry?, LegacyRescueFailure>(value[wanted]);
    }
  }

  Future<Result<secrets.LegacyRescueAdmission, secrets.LegacyRescueFailure>>
  _openOnce(int generation) async {
    final drained = await _drainRetired();
    if (drained case Err(:final failure)) return Err(failure);
    if (generation != _generation) {
      // A second lock ended the session while the previous close was still
      // unconfirmed. Nothing native may run for it: no inspection and no
      // preparation in the background. The caller's own generation check
      // reports the request as stale with its usual failure.
      return const Err(
        secrets.LegacyStoreUnavailableFailure(
          secrets.LegacyStoreProblem.changed,
        ),
      );
    }
    // The token is registered synchronously, before the open's first native
    // call, so a revoke that lands at any point of the attempt reaches the
    // opening that holds the engine — including while its preparation runs.
    final cancellation = secrets.LegacyRescueCancellation();
    _opening = cancellation;
    try {
      return await _open(cancellation: cancellation);
    } on Exception {
      // The opener crosses the native boundary; nothing it throws may crash
      // the only screen this cohort can reach.
      return const Err(secrets.LegacyRescueUnavailableFailure());
    } finally {
      if (identical(_opening, cancellation)) _opening = null;
    }
  }

  /// Retries a native revocation that was not confirmed. A newer rescue is
  /// never opened while an older grant may still be live on this engine.
  Future<Result<void, secrets.LegacyRescueFailure>> _drainRetired() async {
    final closing = _closing;
    if (closing != null) {
      // A close started by [revoke] must settle before the engine is reused.
      // An unconfirmed one is handled by the retired retry below.
      await closing;
      if (identical(_closing, closing)) _closing = null;
    }
    final opening = _retiredOpening;
    if (opening != null) {
      // A cancelled opening whose lock was unconfirmed may still have a
      // preparation able to run: it is asked again before anything reopens.
      try {
        if (await opening.cancel() case Ok()) {
          _retiredOpening = null;
        } else {
          return const Err(
            secrets.LegacyStoreUnavailableFailure(
              secrets.LegacyStoreProblem.changed,
            ),
          );
        }
      } on Exception {
        return const Err(
          secrets.LegacyStoreUnavailableFailure(
            secrets.LegacyStoreProblem.changed,
          ),
        );
      }
    }
    final retired = _retired;
    if (retired == null) {
      return const Ok<void, secrets.LegacyRescueFailure>(null);
    }
    try {
      if (await retired.close() case Ok()) {
        _retired = null;
        return const Ok<void, secrets.LegacyRescueFailure>(null);
      }
    } on Exception {
      // The local seal is already gone; a later attempt tries the native lock
      // again. Until then the store is not safe to reopen.
    }
    // An unconfirmed old grant is a store this build cannot read safely.
    return const Err(
      secrets.LegacyStoreUnavailableFailure(secrets.LegacyStoreProblem.changed),
    );
  }

  /// Cancels an in-flight opening and keeps it for a retry when the engine did
  /// not confirm the lock.
  Future<Result<void, LegacyRescueFailure>> _cancelOpening(
    secrets.LegacyRescueCancellation opening,
  ) async {
    try {
      if (await opening.cancel() case Ok()) {
        return const Ok<void, LegacyRescueFailure>(null);
      }
    } on Exception {
      // The local session is already over; only the native confirmation is
      // missing.
    }
    _retiredOpening = opening;
    return const Err(LegacyRescueUnexpectedFailure());
  }

  Future<Result<void, LegacyRescueFailure>> _close(
    secrets.LegacyRescue? rescue,
  ) async {
    if (rescue == null) return const Ok<void, LegacyRescueFailure>(null);
    try {
      if (await rescue.close() case Ok()) {
        return const Ok<void, LegacyRescueFailure>(null);
      }
    } on Exception {
      // The local token is already revoked; only the native confirmation is
      // missing.
    }
    _retired = rescue;
    return const Err(LegacyRescueUnexpectedFailure());
  }

  Future<void> _closeQuietly(secrets.LegacyRescue rescue) async {
    try {
      if (await rescue.close() case Err()) _retire(rescue);
    } on Exception {
      _retire(rescue);
    }
  }

  void _retire(secrets.LegacyRescue rescue) => _retired ??= rescue;

  void _adopt(secrets.LegacyRescue rescue) {
    _session = rescue;
    _authorized = false;
    _inventory = const [];
    _actualFingerprints = null;
    _pinRequired = rescue.state.pinRequired;
    _expectedSeedCount = rescue.state.seedCount;
    _pinLockout = rescue.state.retryAfter;
    final count = rescue.state.seedCount;
    if (_refs.length != count) {
      _refs = [
        for (var index = 0; index < count; index++)
          LegacyRescueWalletRef('wallet-${index + 1}'),
      ];
    }
  }

  /// Ends the local session at call time, before the native close.
  secrets.LegacyRescue? _detach() {
    _generation++;
    _authorized = false;
    _inventory = const [];
    _actualFingerprints = null;
    final rescue = _session;
    _session = null;
    return rescue;
  }

  void _invalidate() {
    _generation++;
    _authorized = false;
    _inventory = const [];
  }

  bool _matchesExpected(secrets.LegacyRescueState state) {
    final pinRequired = _pinRequired;
    final expected = _expectedSeedCount;
    return pinRequired != null &&
        expected != null &&
        state.pinRequired == pinRequired &&
        state.seedCount == expected;
  }

  LegacyRescueReady _ready({required bool actual}) {
    return LegacyRescueReady(
      pinRequired: _pinRequired ?? false,
      wallets: [
        for (var index = 0; index < _refs.length; index++)
          LegacyRescueWallet(
            ref: _refs[index],
            // Before authorization only the prepared count is known.
            isReadable: !actual || _readableAt(index),
            // The safe kind is known only after an authorized read. Raw
            // material never leaves the package.
            recovery: actual ? _recoveryAt(index) : null,
          ),
      ],
      pinLockout: _pinLockout,
    );
  }

  bool _readableAt(int index) =>
      index < _inventory.length && _inventory[index].readable;

  LegacyRescueRecoveryKind? _recoveryAt(int index) =>
      index < _inventory.length ? _inventory[index].recovery : null;

  LegacyRescueRecoveryKind? _recoveryOf(secrets.LegacySeedEntry? entry) {
    return switch (entry) {
      secrets.LegacySeed(:final kind) =>
        kind == secrets.LegacySeedKind.mnemonic
            ? LegacyRescueRecoveryKind.mnemonic
            : LegacyRescueRecoveryKind.bytesOnly,
      _ => null,
    };
  }

  LegacyRescueFailure _admissionFailure(secrets.LegacyRescueFailure failure) {
    return switch (failure) {
      secrets.LegacyStoreUnavailableFailure(
        problem: secrets.LegacyStoreProblem.locked ||
            secrets.LegacyStoreProblem.unreadable,
      ) =>
        const LegacyRescueStoreUnreadableFailure(),
      secrets.LegacyStoreUnavailableFailure() =>
        const LegacyRescueStoreAmbiguousFailure(),
      secrets.LegacySeedUnreadableFailure() ||
      secrets.LegacyRescueUnavailableFailure() =>
        const LegacyRescueStoreUnreadableFailure(),
      _ => const LegacyRescueStoreUnreadableFailure(),
    };
  }

  LegacyRescueFailure _readFailure(secrets.LegacyRescueFailure failure) {
    return switch (failure) {
      // The grant this adapter believed it held is gone. The inventory cannot
      // be trusted, so the store is ambiguous rather than silently re-read.
      secrets.LegacyRescueNotAuthorizedFailure() =>
        const LegacyRescueStoreAmbiguousFailure(),
      _ => _admissionFailure(failure),
    };
  }

  LegacyRescueFailure _authorizeFailure(secrets.LegacyRescueFailure failure) {
    return switch (failure) {
      secrets.LegacyPinRejectedFailure() =>
        const LegacyRescuePinRejectedFailure(),
      secrets.LegacyPinLockedFailure(:final retryAfter) =>
        LegacyRescuePinLockedFailure(_seconds(retryAfter)),
      secrets.LegacyStoreUnavailableFailure(
        problem: secrets.LegacyStoreProblem.locked ||
            secrets.LegacyStoreProblem.unreadable,
      ) =>
        const LegacyRescuePinUnavailableFailure(),
      secrets.LegacyStoreUnavailableFailure() =>
        const LegacyRescueStoreAmbiguousFailure(),
      _ => const LegacyRescuePinUnavailableFailure(),
    };
  }

  static int _seconds(Duration duration) =>
      duration <= Duration.zero ? 0 : (duration.inMilliseconds / 1000).ceil();

  static bool _sameOrder(List<String> left, List<String> right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }
}

/// The sealed handle of one readable legacy seed.
///
/// Only [LegacyRescueAdapter] constructs it, and its [seed] hands out no words,
/// passphrase or bytes: the package keeps the material behind its sealed view.
/// It stops being current as soon as the session that produced it ends, so a
/// handle can never outlive its grant.
final class LegacyRescuedSeedSecret implements LegacyRescueSecret {
  final secrets.LegacySeed seed;

  final bool Function() _stillCurrent;

  const LegacyRescuedSeedSecret._(this.seed, this._stillCurrent);

  @override
  bool get isCurrent => _stillCurrent() && seed.isCurrent;

  @override
  LegacyRescueRecoveryKind get recovery =>
      seed.kind == secrets.LegacySeedKind.mnemonic
      ? LegacyRescueRecoveryKind.mnemonic
      : LegacyRescueRecoveryKind.bytesOnly;
}

import 'dart:async';
import 'dart:io' show Platform;

import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import 'package:legacy_rescue/src/domain/legacy_seed_inventory.dart';
import 'package:legacy_rescue/src/data/legacy_rescue_channel.dart';
import 'package:legacy_rescue/src/data/legacy_rescue_reader.dart';
import 'package:legacy_rescue/src/data/legacy_rescue_transport.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_failure.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_presence.dart';
import 'package:legacy_rescue/src/domain/legacy_seed.dart';
import 'package:legacy_rescue/src/domain/legacy_store_state.dart';

/// What the previous install's storage means for startup.
///
/// The classification is exclusive and never inferred from a failure: only
/// [LegacyStoreReadable] allows a PIN gate, and only [LegacyStoreNotApplicable]
/// allows the normal flow to continue as if there were nothing to rescue.
sealed class LegacyStoreAdmission {
  const LegacyStoreAdmission();
}

enum LegacyStoreNotApplicableReason {
  /// No secure store and no trace of a previous install.
  freshInstall,

  /// A store in the current format: the normal upgrade path owns it.
  modernStore,
}

final class LegacyStoreNotApplicable extends LegacyStoreAdmission {
  final LegacyStoreNotApplicableReason reason;

  const LegacyStoreNotApplicable(this.reason);
}

enum LegacyStoreBlockedReason {
  /// A previous install left data but no readable secure store.
  storeMissing,
}

/// The rescue must not run and must not be replaced by a confirmation or a
/// delete instruction. The terminal screen offers support, never a fresh start.
final class LegacyStoreBlocked extends LegacyStoreAdmission {
  final LegacyStoreBlockedReason reason;

  const LegacyStoreBlocked(this.reason);
}

/// A legacy store this rescue can read, once the historical PIN is accepted.
final class LegacyStoreReadable extends LegacyStoreAdmission {
  final LegacyRescue rescue;

  const LegacyStoreReadable(this.rescue);
}

/// The inspection-only classification behind [LegacyRescuePresence].
enum _StoreKind { freshInstall, modernStore, legacyStore, missingStore }

_StoreKind _kindOf(LegacyInspection inspection) => switch (inspection.format) {
  LegacyStoreFormat.empty when inspection.priorStoreHint =>
    _StoreKind.missingStore,
  LegacyStoreFormat.empty => _StoreKind.freshInstall,
  LegacyStoreFormat.gcm => _StoreKind.modernStore,
  LegacyStoreFormat.esp ||
  LegacyStoreFormat.cbc ||
  LegacyStoreFormat.mixed => _StoreKind.legacyStore,
};

LegacyRescuePresence _presenceOf(_StoreKind kind) => switch (kind) {
  _StoreKind.freshInstall ||
  _StoreKind.modernStore => LegacyRescuePresence.normal,
  _StoreKind.legacyStore => LegacyRescuePresence.legacyCandidate,
  _StoreKind.missingStore => LegacyRescuePresence.blocked,
};

/// Answers, from any engine and without opening a historical seed, whether this device still holds a previous install's seeds.
///
/// It is the background-safe probe, not a rescue: [backgroundMustDefer] calls the native inspection only, and only the foreground's [admit] adds the one record described there.
/// Only [backgroundMustDefer] is part of the capability; [inspect] stays internal to the package, so another member cannot reach the inspection directly.
/// It never prepares, never reads or compares the historical PIN, and never decrypts a historical seed.
/// A store under only the current plugin's key is recognised from its files, without the keystore. Only a store holding both a historical and a current wrapped key is authenticated, and those temporary plaintext bytes are cleared without being converted to text or delivered to Dart.
/// The probe starts no attempt budget, so it is safe in a WorkManager engine while the foreground owns the store.
/// A [LegacyRescuePresence.legacyCandidate] means the foreground `LegacyRescue` is the only thing that may read them; this probe says nothing about them beyond that.
/// A failed inspection is a [LegacyRescueFailure] — never [LegacyRescuePresence.normal].
final class LegacyRescueProbe {
  const LegacyRescueProbe._();

  /// Classifies the previous install's storage, read-only.
  ///
  /// Not part of the capability: other members call
  /// [backgroundMustDefer]. The feature's own admission and the package's tests
  /// use this seam; nothing outside the package may.
  @internal
  static Future<Result<LegacyRescuePresence, LegacyRescueFailure>> inspect() =>
      inspectWith(const MethodChannelLegacyRescueTransport());

  /// The seam the package's own tests use. Not part of the capability.
  @internal
  static Future<Result<LegacyRescuePresence, LegacyRescueFailure>> inspectWith(
    LegacyRescueTransport transport,
  ) async {
    final inspection = await LegacyRescueReader(transport).inspect();
    return switch (inspection) {
      Err(:final failure) => Err(failure),
      Ok(:final value) => Ok(_presenceOf(_kindOf(value))),
    };
  }

  /// The foreground's classification: [inspect], then a record that the
  /// current plugin owns a device no install has touched.
  ///
  /// The first launch creates the application database before it stores its
  /// first secret. Without the record, a launch that stops in between would
  /// read ever after as a previous install whose store went missing. The record
  /// is best effort: failing to write it never changes the classification.
  @internal
  static Future<Result<LegacyRescuePresence, LegacyRescueFailure>> admit() =>
      admitWith(const MethodChannelLegacyRescueTransport());

  /// The seam the package's own tests use. Not part of the capability.
  @internal
  static Future<Result<LegacyRescuePresence, LegacyRescueFailure>> admitWith(
    LegacyRescueTransport transport,
  ) async {
    final reader = LegacyRescueReader(transport);
    final inspection = await reader.inspect();
    switch (inspection) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        final kind = _kindOf(value);
        if (kind == _StoreKind.freshInstall) await reader.claim();
        return Ok(_presenceOf(kind));
    }
  }

  /// Whether a headless engine must defer to the foreground rescue.
  ///
  /// A normal store, and every non-Android platform, lets the ordinary
  /// background path run; a candidate, a blocked store and a failed inspection
  /// all defer, and retry, instead of acknowledging work that is not the
  /// engine's to complete. The native inspection exists only on Android, so an
  /// unsupported platform is never evidence about the user's seeds.
  @useResult
  static Future<bool> backgroundMustDefer() =>
      defersBackgroundStorage(inspect: inspect, isAndroid: Platform.isAndroid);
}

/// The background deferral policy, with its seams.
///
/// Not part of the capability: composition calls
/// [LegacyRescueProbe.backgroundMustDefer]. The package's own tests script the
/// classification here instead of installing a MethodChannel.
@internal
@useResult
Future<bool> defersBackgroundStorage({
  required LegacyRescueInspect inspect,
  required bool isAndroid,
}) async {
  if (!isAndroid) return false;
  final inspection = await inspect();
  return switch (inspection) {
    // A normal store is the only classification that lets this headless engine
    // open platform paths, databases or secrets.
    Ok(value: LegacyRescuePresence.normal) => false,
    Ok() || Err() => true,
  };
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
  final LegacyRescueReader _reader;
  final LegacySeedScope _scope = LegacySeedScope();
  LegacyStoreState _state;
  int _generation = 0;
  bool _closed = false;

  /// Whether the engine confirmed its preparation is gone. `_closed` is the
  /// local revocation, which never waits on the native side; this is the native one.
  bool _revoked = false;

  /// The one native close shared by concurrent callers. Cleared on failure so
  /// a later caller can retry the same still-prepared handle.
  Future<Result<void, LegacyRescueFailure>>? _closing;

  LegacyRescue._(this._reader, this._state);

  /// Inspects the previous install's storage and admits the rescue only when
  /// it is unambiguous.
  ///
  /// An empty store with no trace of a previous install, or a store in the
  /// current format, is [LegacyStoreNotApplicable] — the normal flow owns
  /// those. Evidence of a previous install without any store is
  /// [LegacyStoreBlocked]; everything unreadable is a failure, and retryable.
  /// Nothing here is destructive.
  ///
  /// [cancellation] is the caller's hold on this attempt. A cancelled open
  /// hands back no rescue: one it had already prepared is closed before it is
  /// returned, so a screen that went away never keeps a live session.
  static Future<Result<LegacyStoreAdmission, LegacyRescueFailure>> open({
    LegacyRescueCancellation? cancellation,
  }) => openWith(
    const MethodChannelLegacyRescueTransport(),
    cancellation: cancellation,
  );

  /// The seam the package's own tests use. Not part of the capability.
  @internal
  static Future<Result<LegacyStoreAdmission, LegacyRescueFailure>> openWith(
    LegacyRescueTransport transport, {
    LegacyRescueCancellation? cancellation,
  }) => _LegacyRescueOpening(transport, cancellation)._admission;

  /// Whether a PIN is configured, how many seeds exist, and how long the
  /// historical attempt budget still refuses a comparison.
  LegacyStoreState get state => _state;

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
  Future<Result<LegacySeedInventory, LegacyRescueFailure>> reveal(
    String pin,
  ) async {
    if (_closed) return const Err(LegacyRescueNotAuthorizedFailure());
    if (_state.pinRequired && (pin.isEmpty || pin.length > 128)) {
      // Refused before the comparison: an impossible guess must not spend a
      // counted attempt.
      return const Err(LegacyPinRejectedFailure());
    }
    final generation = ++_generation;
    final result = await _reader.reveal(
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
      _state = LegacyStoreState(
        pinRequired: _state.pinRequired,
        seedCount: _state.seedCount,
        retryAfter: retryAfter,
      );
    }
    return failure;
  }

  LegacySeedInventory _accepted(LegacySeedInventory seeds) {
    _state = LegacyStoreState(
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
    if (_closing case final closing?) return closing;
    final closing = _reader.lock();
    _closing = closing;
    final result = await closing;
    if (result case Ok()) {
      _revoked = true;
    } else if (identical(_closing, closing)) {
      _closing = null;
    }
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
/// It never reserves the whole engine: each preparation has its own opaque
/// handle, closed if the opening completes after cancellation instead of being
/// handed back. Other openings cannot share or revoke that preparation.
final class _LegacyRescueOpening {
  final LegacyRescueReader _reader;

  late final Future<Result<LegacyStoreAdmission, LegacyRescueFailure>>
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
  ) : _reader = LegacyRescueReader(transport) {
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

  Future<Result<LegacyStoreAdmission, LegacyRescueFailure>> _run() async {
    if (_cancelled) return const Err(LegacyRescueUnavailableFailure());
    final inspection = await _reader.inspect();
    switch (inspection) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        final settled = _settled(_kindOf(value));
        if (settled != null) return Ok(settled);
        if (_cancelled) return const Err(LegacyRescueUnavailableFailure());
        switch (await _reader.prepare()) {
          // A zero-seed store is refused before any rescue exists; the opening
          // is not a failed read, it is an unreadable previous install.
          case Err(:final failure):
            return Err(failure);
          case Ok(:final value):
            final rescue = LegacyRescue._(
              _reader,
              LegacyStoreState(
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
            return Ok(LegacyStoreReadable(rescue));
        }
    }
  }

  /// The admission the inspection alone decides, or null for a legacy store,
  /// which is admitted only once it has been prepared.
  static LegacyStoreAdmission? _settled(_StoreKind kind) => switch (kind) {
    _StoreKind.freshInstall => const LegacyStoreNotApplicable(
      LegacyStoreNotApplicableReason.freshInstall,
    ),
    _StoreKind.modernStore => const LegacyStoreNotApplicable(
      LegacyStoreNotApplicableReason.modernStore,
    ),
    _StoreKind.missingStore => const LegacyStoreBlocked(
      LegacyStoreBlockedReason.storeMissing,
    ),
    _StoreKind.legacyStore => null,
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

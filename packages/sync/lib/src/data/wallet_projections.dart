import 'dart:async';
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/storage.dart'
    show WalletCatalogueSignal, WalletCatalogueStamp;

import '../domain/coin_freezes.dart';
import '../domain/observed.dart';
import '../domain/ports/wallet_revision_reader_port.dart';
import '../domain/ports/wallet_catalog_port.dart';
import '../domain/sync_failure.dart';
import '../domain/wallet_key.dart';
import '../domain/wallet_revision.dart';
import '../domain/wallet_values.dart';
import 'freeze_authority.dart';

/// Everything one revision of a wallet publishes, mapped once from the native
/// handle and reused for every status that revision is later published with.
/// Never exported: consumers see projections of it.
final class WalletFrameData {
  final WalletRevision revision;
  final Balances balances;
  final CoinList coins;
  final ChainTransactionList transactions;
  final AddressBook addresses;

  /// Null for Liquid, whose index LWK does not expose.
  final OwnershipIndex? ownership;

  const WalletFrameData({
    required this.revision,
    required this.balances,
    required this.coins,
    required this.transactions,
    required this.addresses,
    required this.ownership,
  });
}

/// One publication: the mapped [data] of a revision and its status. A status
/// change at the same revision keeps the same data.
final class WalletFrame {
  final WalletFrameData data;
  final bool stale;

  const WalletFrame(this.data, {required this.stale});

  WalletRevision get revision => data.revision;
  Balances get balances => data.balances;
  CoinList get coins => data.coins;
  ChainTransactionList get transactions => data.transactions;
  AddressBook get addresses => data.addresses;
  OwnershipIndex? get ownership => data.ownership;
}

/// A loaded frame and whether the reader admitted it as the committed
/// revision. A cache served while the writer held the wallet is not admitted.
typedef LoadedFrame = ({WalletFrame frame, bool admitted});

/// Hydrates and maps a wallet without network access. Implementations reuse
/// [current]'s data when its revision is unchanged, so a revision is mapped
/// at most once; they return [current] itself when its staleness is
/// unchanged too.
abstract interface class FrameSource {
  Future<Result<LoadedFrame, SyncFailure>> load(
    WalletKey key,
    WalletFrame? current,
  );

  Future<Result<DerivedAddress, SyncFailure>> derive(
    WalletKey key,
    Keychain keychain,
    int index,
  );
}

/// A source whose frame mapping can be performed against an exact catalogue.
abstract interface class CatalogueFrameSource implements FrameSource {
  Future<Result<LoadedFrame, SyncFailure>> loadFrom(
    WalletKey key,
    WalletFrame? current,
    WalletCatalogPort catalog,
  );
}

bool _sameCatalogue(WalletCatalogueStamp? a, WalletCatalogueStamp b) =>
    a != null && identical(a.grant, b.grant) && a.generation == b.generation;

/// The last committed total mapped under one catalogue, at its own stamp.
typedef _Financial = ({
  WalletCatalogueStamp catalogue,
  WalletRevision stamp,
  BigInt totalSat,
});

/// The published values of every wallet in this isolate.
///
/// A slot holds one immutable frame. Publication builds the whole frame, then
/// assigns the slot's pointer once, then notifies: every `now` read without
/// an await in between sees the same frame.
///
/// Who republishes after a commit made elsewhere: the revision reader emits on
/// [changes] whenever a read finds a new state, and the foreground calls it
/// after every worker outcome (`WalletNativeRuntime.refresh`). A change for a
/// wallet that has a frame or subscribers schedules a reload here.
final class WalletProjections {
  final WalletRevisionReaderPort _revisions;
  final FrameSource _source;
  final FreezePolicy freezes;
  final _slots = <WalletKey, _Slot>{};
  final WalletCatalogueSignal? catalogueSignal;
  final WalletCatalogPort? Function(WalletCatalogueStamp)? bindCatalogue;

  /// Called when an exact catalogue frame installs a different financial
  /// tuple. Wake-ups carry no value: readers recheck currency themselves.
  final void Function(WalletKey)? onFinancial;

  /// Whether a sync currently holds [WalletRevision]'s exact stamp. Only the
  /// foreground revision store can answer this without exposing writer intents
  /// through the public revision reader port.
  final bool Function(WalletRevision)? admitSyncFrame;
  final _pendingReads = <Future<void>>{};
  late final StreamSubscription<WalletRevisionState> _subscription;
  late final StreamSubscription<void> _freezeSubscription;
  bool _closed = false;
  Future<void>? _closing;

  WalletProjections({
    required this._revisions,
    required Stream<WalletRevisionState> changes,
    required this._source,
    required this.freezes,
    this.catalogueSignal,
    this.bindCatalogue,
    this.onFinancial,
    this.admitSyncFrame,
  }) {
    _subscription = changes.listen(_changed);
    // A freeze change republishes coins without reloading any wallet.
    _freezeSubscription = freezes.changes.listen((_) {
      if (_closed) return;
      for (final slot in _slots.values.toList()) {
        slot.notify();
      }
    });
  }

  bool get isClosed => _closed;

  _Slot _slot(WalletKey key) => _slots.putIfAbsent(key, _Slot.new);

  /// Retains only the scalar. Does not publish a general-purpose wallet frame
  /// (which would wake observers and schedule address or freeze reads).
  Future<Result<WalletRevision, SyncFailure>> retainBalance(
    WalletKey key,
    WalletCatalogueStamp catalogue, {
    required bool Function() isCurrent,
    required Result<WalletRevisionState, SyncFailure> Function() readCommitted,
    required Future<Result<BigInt, SyncFailure>> Function(WalletRevision)
    mapBalance,
    Future<void> Function()? beforePublication,
  }) {
    bool current() => !_closed && isCurrent();
    if (!current()) return Future.value(const Err(SyncClosedFailure()));
    final slot = _slot(key);
    final run = slot.tail.then<Result<WalletRevision, SyncFailure>>((_) async {
      if (!current()) return const Err(SyncClosedFailure());
      final epoch = slot.epoch;
      final initial = readCommitted();
      if (initial case Err(:final failure)) return Err(failure);
      final stamp =
          (initial as Ok<WalletRevisionState, SyncFailure>).value.stamp;
      final balance = await mapBalance(stamp);
      if (!current()) return const Err(SyncClosedFailure());
      if (balance case Err(:final failure)) return Err(failure);
      if (beforePublication != null) await beforePublication();
      if (!current()) return const Err(SyncClosedFailure());
      if (slot.epoch != epoch) return const Err(SyncNotFoundFailure());
      final settled = readCommitted();
      if (settled case Err(:final failure)) return Err(failure);
      if ((settled as Ok<WalletRevisionState, SyncFailure>).value.stamp !=
          stamp) {
        return const Err(SyncBusyFailure());
      }
      final financial = (
        catalogue: catalogue,
        stamp: stamp,
        totalSat: (balance as Ok<BigInt, SyncFailure>).value,
      );
      _retain(slot, key, financial, pin: true);
      return Ok(stamp);
    });
    slot.tail = run.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return run;
  }

  /// The active generation of [key], from revision metadata only.
  Future<Result<int, SyncFailure>> generation(WalletKey key) async {
    if (_closed) return const Err(SyncClosedFailure());
    final result = await _trackRead(_revisions.read(key));
    if (_closed) return const Err(SyncClosedFailure());
    return switch (result) {
      Ok(:final value) when value.lifecycle == WalletLifecycle.deleted =>
        const Err(SyncNotFoundFailure()),
      Ok(:final value) => Ok(value.stamp.generation),
      Err(:final failure) => Err(failure),
    };
  }

  // Generation reads and address derivations run outside the per-wallet queue.
  Future<T> _trackRead<T>(Future<T> read) {
    late final Future<void> settled;
    void forget() {
      _pendingReads.remove(settled);
    }

    settled = read.then<void>(
      (_) => forget(),
      onError: (Object _, StackTrace _) => forget(),
    );
    _pendingReads.add(settled);
    return read;
  }

  /// Loads the frame at the latest committed revision, without network.
  /// Calls for one wallet run one after the other.
  Future<Result<WalletRevision, SyncFailure>> load(
    WalletKey key,
    int generation, {
    WalletCatalogueStamp? catalogue,
  }) async => switch (await _enqueue(key, generation, catalogue: catalogue)) {
    Ok(:final value) => Ok(value.frame.revision),
    Err(:final failure) => Err(failure),
  };

  /// Repairs [key]'s published frame after work that may have moved the
  /// committed revision without publishing it — typically a sync worker
  /// returning.
  ///
  /// A same-stamp resolution reproduces the state already published, so the
  /// revision stream stays silent, and a load that published the frame it held
  /// as stale leaves nothing to ask again. Only a source read can restore
  /// `ready`: this pass never promotes a frame from metadata alone, and never
  /// invalidates the one already published.
  ///
  /// The pass runs after the work already queued for [key]. Requests made while
  /// it runs coalesce into one further pass of the same drain; every caller's
  /// future completes when the drain stops. A refresh is best effort: it never
  /// reports a failure.
  @internal
  Future<void> requestFrameRefresh(WalletKey key) {
    if (_closed) return Future.value();
    final slot = _slots[key];
    // Nothing was ever published for this wallet here: a frame is only created
    // by a load, so there is nothing to repair and no slot to create.
    if (slot == null) return Future.value();
    final settled = slot.refreshSettled ??= Completer<void>();
    if (slot.refreshing) {
      // The pass in flight may have read metadata before this request: ask for
      // one more pass of it rather than queueing a second drain behind it.
      slot.refreshAgain = true;
      return settled.future;
    }
    slot.refreshing = true;
    final run = slot.tail.then((_) => _refreshFrames(key, slot));
    slot.tail = run.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return run;
  }

  Future<void> _refreshFrames(WalletKey key, _Slot slot) async {
    try {
      do {
        slot.refreshAgain = false;
        await _refreshFrame(key, slot);
      } while (!_closed && slot.refreshAgain);
    } on Object {
      // A refresh serves a worker outcome after the fact: a failure here says
      // nothing about the commit and must leave the published frame as it is.
    } finally {
      slot.refreshing = false;
      slot.refreshAgain = false;
      final settled = slot.refreshSettled;
      slot.refreshSettled = null;
      settled?.complete();
    }
  }

  Future<void> _refreshFrame(WalletKey key, _Slot slot) async {
    if (_closed) return;
    final frame = slot.frame;
    // As on the revision stream: no frame and no one watching means no work.
    if (frame == null && slot.listeners.isEmpty) return;
    final WalletRevisionState initial;
    switch (await _revisions.read(key)) {
      case Err():
        // An unreadable or missing record proves nothing about the frame.
        return;
      case Ok(:final value):
        initial = value;
    }
    if (_closed) return;
    // Only an active wallet has a committed revision to publish: a pending
    // write, a delete or a quarantine keeps the last complete frame untouched.
    if (initial.lifecycle != WalletLifecycle.active) return;
    // The committed state is the one already published: nothing to repair.
    // Same predicate as the revision stream.
    if (frame != null &&
        frame.revision == initial.stamp &&
        frame.stale == initial.syncFailed) {
      return;
    }
    final epoch = slot.epoch;
    final LoadedFrame loaded;
    switch (await _source.load(key, frame)) {
      case Err():
        // Busy or failed reads are not evidence that the commit changed, and
        // never invalidate or clear the frame already published.
        return;
      case Ok(:final value):
        loaded = value;
    }
    if (_closed) return;
    // A cache served while a writer held the wallet proves nothing, and a
    // frame for another generation is not this wallet's revision.
    if (!loaded.admitted ||
        loaded.frame.revision.key != key ||
        loaded.frame.revision.generation != initial.stamp.generation) {
      return;
    }
    final next = loaded.frame;
    final WalletRevisionState committed;
    switch (await _revisions.read(key)) {
      case Err():
        return;
      case Ok(:final value):
        committed = value;
    }
    if (_closed) return;
    // Publishing claims this is the committed revision, so it must still be
    // that revision, active, and not deleted or re-imported meanwhile.
    if (committed.lifecycle != WalletLifecycle.active ||
        committed.stamp != next.revision ||
        slot.epoch != epoch) {
      return;
    }
    if (!identical(next, slot.frame)) _publish(key, slot, next);
  }

  Future<Result<({WalletFrame frame, bool exact}), SyncFailure>> _enqueue(
    WalletKey key,
    int generation, {
    WalletCatalogueStamp? catalogue,
  }) {
    if (_closed) return Future.value(const Err(SyncClosedFailure()));
    final signal = catalogueSignal;
    final stamp = catalogue ?? signal?.capture();
    final bound = stamp == null ? null : bindCatalogue?.call(stamp);
    if (signal != null && bound == null) {
      return Future.value(const Err(SyncClosedFailure()));
    }
    final slot = _slot(key);
    final run = slot.tail.then(
      (_) => _load(key, slot, generation, stamp, bound),
    );
    slot.tail = run.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return run;
  }

  Future<Result<({WalletFrame frame, bool exact}), SyncFailure>> _load(
    WalletKey key,
    _Slot slot,
    int generation,
    WalletCatalogueStamp? catalogue,
    WalletCatalogPort? bound,
  ) async {
    bool currentCatalogue() =>
        !_closed &&
        (catalogue == null || catalogueSignal?.isCurrent(catalogue) == true);
    if (!currentCatalogue()) return const Err(SyncClosedFailure());
    // A delete or re-import seen while this load runs invalidates it.
    final epoch = slot.epoch;
    final state = await _revisions.read(key);
    if (!currentCatalogue()) return const Err(SyncClosedFailure());
    final WalletRevisionState initial;
    switch (state) {
      case Err(:final failure):
        if (failure is SyncNotFoundFailure) _fail(key, slot, failure);
        return Err(failure);
      case Ok(:final value):
        if (value.lifecycle == WalletLifecycle.deleted) {
          _fail(key, slot, const SyncNotFoundFailure());
          return const Err(SyncNotFoundFailure());
        }
        if (value.stamp.generation != generation) {
          return const Err(SyncNotFoundFailure());
        }
        initial = value;
    }
    final prior = slot.frame;
    final current =
        prior?.revision.generation == generation &&
            (catalogue == null ||
                _sameCatalogue(slot.frameCatalogue, catalogue))
        ? prior
        : null;
    final source = _source;
    Result<LoadedFrame, SyncFailure> result;
    if (current != null &&
        initial.lifecycle == WalletLifecycle.pendingWrite &&
        admitSyncFrame?.call(current.revision) == true) {
      // A sync does not invalidate the last complete frame. Avoid reopening
      // native storage, even when this reader has no cached native handle.
      result = Ok<LoadedFrame, SyncFailure>((
        frame: _stale(current),
        admitted: false,
      ));
    } else {
      result = bound != null && source is CatalogueFrameSource
          ? await source.loadFrom(key, current, bound)
          : await source.load(key, current);
    }
    if (!currentCatalogue()) return const Err(SyncClosedFailure());
    // The writer may have begun after the initial metadata read. Recheck its
    // intent and the full candidate stamp before using a busy fallback.
    if (result case Err(failure: SyncBusyFailure())
        when current != null &&
            admitSyncFrame?.call(current.revision) == true) {
      result = Ok<LoadedFrame, SyncFailure>((
        frame: _stale(current),
        admitted: false,
      ));
    }
    switch (result) {
      case Err(:final failure):
        _fail(key, slot, failure, invalidating: failure is! SyncBusyFailure);
        return Err(failure);
      case Ok(value: (:final frame, :final admitted)):
        // Exact only when the reader admitted this revision and it is still
        // the committed one once the load is over: a witness read before the
        // load would accept a cache the writer has since moved past.
        final settled = await _revisions.read(key);
        if (!currentCatalogue()) return const Err(SyncClosedFailure());
        // Nothing is published for a generation a delete or a re-import has
        // ended, even when the mapping started before it.
        if (slot.epoch != epoch) return const Err(SyncNotFoundFailure());
        final WalletRevisionState committed;
        switch (settled) {
          case Err(:final failure):
            if (failure is SyncNotFoundFailure) _fail(key, slot, failure);
            return Err(failure);
          case Ok(:final value)
              when value.lifecycle == WalletLifecycle.deleted ||
                  value.stamp.generation != frame.revision.generation:
            _fail(key, slot, const SyncNotFoundFailure());
            return const Err(SyncNotFoundFailure());
          case Ok(:final value):
            committed = value;
        }
        final reusedCurrent =
            current != null && identical(current.data, frame.data);
        // A source may return its stale cache for any writer intent. Only a
        // sync at this exact stamp may keep an already catalogue-valid frame;
        // repair, receive and every other pending write invalidate it.
        if (committed.lifecycle == WalletLifecycle.pendingWrite &&
            !(reusedCurrent && admitSyncFrame?.call(frame.revision) == true)) {
          _fail(key, slot, const SyncBusyFailure());
          return const Err(SyncBusyFailure());
        }
        final exact =
            admitted &&
            frame.revision.key == key &&
            frame.revision.generation == generation &&
            committed.lifecycle == WalletLifecycle.active &&
            committed.stamp == frame.revision;
        slot.frameCatalogue = exact
            ? catalogue
            : reusedCurrent
            ? slot.frameCatalogue
            : null;
        if (exact &&
            catalogue != null &&
            bound != null &&
            source is CatalogueFrameSource) {
          _retain(slot, key, (
            catalogue: catalogue,
            stamp: frame.revision,
            totalSat: frame.balances.totalSat,
          ));
        } else if (catalogue != null &&
            !_sameCatalogue(slot.financial?.catalogue, catalogue)) {
          // Only a frame mapped under a different catalogue proves this total
          // wrong. A frame the reader could not admit, or one mapped for
          // another revision, still leaves the committed total displayable at
          // its own stamp until a proven frame replaces it.
          _clearFinancial(slot, key);
        }
        if (!identical(frame, slot.frame)) _publish(key, slot, frame);
        if (frame.revision.generation != generation) {
          return const Err(SyncNotFoundFailure());
        }
        return Ok((frame: frame, exact: exact));
    }
  }

  WalletFrame _stale(WalletFrame frame) =>
      frame.stale ? frame : WalletFrame(frame.data, stale: true);

  BigInt? retainedTotal(WalletCatalogueStamp catalogue, WalletRevision stamp) {
    if (_closed || catalogueSignal?.isCurrent(catalogue) != true) return null;
    final slot = _slots[stamp.key];
    if (slot == null) return null;
    final exact = slot.financial;
    if (exact != null &&
        _sameCatalogue(exact.catalogue, catalogue) &&
        exact.stamp == stamp) {
      return exact.totalSat;
    }
    // The demand's own amount survives the frames mapped after it, still only
    // at the stamp that demand proved.
    final pinned = slot.financialPinned;
    if (pinned != null &&
        _sameCatalogue(pinned.catalogue, catalogue) &&
        pinned.stamp == stamp) {
      return pinned.totalSat;
    }
    return null;
  }

  /// Loads, then returns the frame only if the reader admitted it and it was
  /// still the committed revision at the end of the load.
  Future<Result<WalletFrame, SyncFailure>> exact(
    WalletKey key,
    int generation,
  ) async => switch (await _enqueue(key, generation)) {
    // A busy writer can make the reader serve an older revision, or only its
    // cache: protocol decisions must not rely on either.
    Ok(value: (:final frame, exact: true)) => Ok(frame),
    Ok() => const Err(SyncBusyFailure()),
    Err(:final failure) => Err(failure),
  };

  void _publish(WalletKey key, _Slot slot, WalletFrame frame) {
    final generation = frame.revision.generation;
    if (slot.frame?.revision.generation != generation) {
      slot.derived.clear();
      slot.deriveFailures.clear();
    }
    slot.frame = frame;
    slot.failure = null;
    slot.notify();
    // Serve the addresses requested before this generation had a frame.
    slot.requested.removeWhere((request) => request.$1 < generation);
    for (final (requested, keychain, index) in slot.requested.toList()) {
      if (requested == generation) _derive(key, generation, keychain, index);
    }
  }

  /// Installs the displayable total and wakes display readers only when the
  /// catalogue, stamp or amount actually changed.
  ///
  /// [pin] also adopts [value] as the amount the last admitted demand proved.
  /// A pinned amount stays displayable at its own stamp while later exact
  /// frames replace the current one, because the display admission the demand
  /// proved outlives the frame that happened to carry it.
  void _retain(
    _Slot slot,
    WalletKey key,
    _Financial value, {
    bool pin = false,
  }) {
    final previous = slot.financial;
    final pinned = slot.financialPinned;
    slot.financial = value;
    if (pin) slot.financialPinned = value;
    final changed =
        previous == null ||
        previous.stamp != value.stamp ||
        previous.totalSat != value.totalSat ||
        !_sameCatalogue(previous.catalogue, value.catalogue);
    final repinned =
        pin &&
        (pinned == null ||
            pinned.stamp != value.stamp ||
            pinned.totalSat != value.totalSat ||
            !_sameCatalogue(pinned.catalogue, value.catalogue));
    if (changed || repinned) onFinancial?.call(key);
  }

  /// Drops the displayable and pinned totals, waking display readers when
  /// either existed: they must stop offering an amount the projections no
  /// longer retain.
  void _clearFinancial(_Slot slot, WalletKey key) {
    if (slot.financial == null && slot.financialPinned == null) return;
    slot.financial = null;
    slot.financialPinned = null;
    onFinancial?.call(key);
  }

  void _fail(
    WalletKey key,
    _Slot slot,
    SyncFailure failure, {
    bool invalidating = true,
  }) {
    // A busy answer proves nothing about the commit: it keeps the total
    // retained for its stamp.
    if (invalidating) slot.epoch++;
    slot.frame = null;
    slot.frameCatalogue = null;
    if (invalidating) _clearFinancial(slot, key);
    slot.failure = failure;
    slot.derived.clear();
    slot.deriveFailures.clear();
    slot.notify();
  }

  void _changed(WalletRevisionState state) {
    final key = state.stamp.key;
    final slot = _slots[key];
    if (_closed || slot == null) return;
    if (state.lifecycle == WalletLifecycle.deleted) {
      _fail(key, slot, const SyncNotFoundFailure());
      return;
    }
    final frame = slot.frame;
    if (frame == null && slot.listeners.isEmpty) return;
    if (frame != null &&
        frame.revision == state.stamp &&
        frame.stale == state.syncFailed) {
      return;
    }
    if (state.lifecycle != WalletLifecycle.active) return;
    unawaited(load(key, state.stamp.generation));
  }

  void _derive(WalletKey key, int generation, Keychain keychain, int index) {
    final slot = _slot(key);
    final id = (keychain, index);
    if (_closed ||
        slot.derived.containsKey(id) ||
        slot.deriving.contains(id) ||
        slot.frame?.revision.generation != generation) {
      return;
    }
    slot.deriving.add(id);
    unawaited(
      _trackRead(_source.derive(key, keychain, index)).then((result) {
        slot.deriving.remove(id);
        if (_closed || slot.frame?.revision.generation != generation) return;
        switch (result) {
          case Ok(:final value):
            slot.derived[id] = value;
          case Err(:final failure):
            slot.deriveFailures[id] = failure;
        }
        slot.notify();
      }),
    );
  }

  /// A projection of [key]'s frame for a handle of [generation].
  Observed<WalletValue<D>> observe<D extends Object>(
    WalletKey key,
    int generation,
    D? Function(WalletFrame) select, {
    SyncFailure absent = const SyncUnsupportedNetworkFailure(),
  }) => _Projection<D>(this, _slot(key), generation, (frame, slot) {
    final data = select(frame);
    return data == null ? Err(absent) : Ok(data);
  });

  /// [key]'s coins with the freezes applied. Unavailable, never unfrozen,
  /// while the freezes are not known.
  Observed<WalletCoins> coins(WalletKey key, int generation) =>
      _Projection<CoinList>(this, _slot(key), generation, (frame, slot) {
        final snapshot = freezes.snapshot;
        if (snapshot == null) {
          final failure = freezes.failure;
          return failure == null ? null : Err(failure);
        }
        return Ok(slot.frozenCoins(frame.data, snapshot));
      }, onDemand: freezes.demand);

  Observed<WalletAddressAt> addressAt(
    WalletKey key,
    int generation,
    int index,
    Keychain keychain,
  ) {
    void schedule() {
      // Remembered, so a request made before the first load is served once
      // a frame is published, without a hydration per subscriber.
      _slot(key).requested.add((generation, keychain, index));
      _derive(key, generation, keychain, index);
    }

    final projection = _Projection<DerivedAddress>(
      this,
      _slot(key),
      generation,
      (frame, slot) {
        final known =
            frame.addresses.at(index, keychain) ??
            slot.derived[(keychain, index)];
        if (known != null) return Ok(known);
        final failure = slot.deriveFailures[(keychain, index)];
        return failure == null ? null : Err(failure);
      },
      onDemand: schedule,
    );
    schedule();
    return projection;
  }

  Observed<WalletOwnership> owns(
    WalletKey key,
    int generation, {
    Uint8List? script,
    Outpoint? outpoint,
  }) => observe<Ownership>(key, generation, (frame) {
    final index = frame.ownership;
    if (index == null) return null;
    return Ownership(
      (script != null && index.ownsScript(script)) ||
          (outpoint != null && index.ownsOutpoint(outpoint)),
    );
  });

  WalletFrame? frameOf(WalletKey key) => _slots[key]?.frame;

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    _closed = true;
    try {
      await Future.wait([_subscription.cancel(), _freezeSubscription.cancel()]);
    } finally {
      for (final slot in _slots.values) {
        slot.closeAll();
      }
      await Future.wait([
        for (final slot in _slots.values) slot.tail,
        ..._pendingReads,
      ]);
    }
  }
}

final class _Slot {
  WalletFrame? frame;
  WalletCatalogueStamp? frameCatalogue;
  ({WalletCatalogueStamp catalogue, WalletRevision stamp, BigInt totalSat})?
  financial;

  /// The amount the last successful [WalletProjections.retainBalance] proved,
  /// kept while later exact frames replace [financial]: display serves it at
  /// its own stamp, and only the admission gates decide whether it still may
  /// be shown.
  _Financial? financialPinned;

  /// Advanced by every invalidation; a load publishes only if it is unchanged.
  int epoch = 0;
  SyncFailure? failure;
  Future<void> tail = Future.value();

  /// A frame refresh in flight for this wallet, and whether a request arrived
  /// while it ran. [refreshSettled] is the pending drain every waiter shares.
  bool refreshing = false;
  bool refreshAgain = false;
  Completer<void>? refreshSettled;
  final derived = <(Keychain, int), DerivedAddress>{};
  final deriveFailures = <(Keychain, int), SyncFailure>{};
  final deriving = <(Keychain, int)>{};

  /// Addresses requested by generation, derived once that generation has a
  /// published frame.
  final requested = <(int, Keychain, int)>{};
  final listeners = <_Listener>{};
  (WalletFrameData, PolicyRevision, CoinList)? _frozen;

  /// [data]'s coins with [snapshot] applied, built once per pair.
  CoinList frozenCoins(WalletFrameData data, FreezeSnapshot snapshot) {
    final memo = _frozen;
    if (memo != null &&
        identical(memo.$1, data) &&
        memo.$2 == snapshot.revision) {
      return memo.$3;
    }
    final coins = data.coins.withFrozen(snapshot.outpoints);
    _frozen = (data, snapshot.revision, coins);
    return coins;
  }

  void notify() {
    for (final listener in listeners.toList()) {
      listener.changed();
    }
  }

  void closeAll() {
    for (final listener in listeners.toList()) {
      listener.close();
    }
    listeners.clear();
  }
}

abstract interface class _Listener {
  void changed();
  void close();
}

/// Reads a slot's current frame. `now` is a pure projection; [onDemand] runs
/// when a value is requested and only schedules work, never inline.
final class _Projection<D extends Object> implements Observed<WalletValue<D>> {
  final WalletProjections _owner;
  final _Slot _slot;
  final int _generation;
  final Result<D, SyncFailure>? Function(WalletFrame, _Slot) _select;
  final void Function()? _onDemand;

  _Projection(
    this._owner,
    this._slot,
    this._generation,
    this._select, {
    this._onDemand,
  });

  @override
  WalletValue<D> get now {
    if (_owner.isClosed) return WalletValue<D>.closed();
    final frame = _slot.frame;
    if (frame == null) {
      final failure = _slot.failure;
      return failure == null
          ? WalletValue<D>.notLoaded()
          : WalletValue<D>.unavailable(failure);
    }
    if (frame.revision.generation != _generation) {
      // A handle never follows a delete or a re-import.
      return WalletValue<D>.unavailable(
        const SyncNotFoundFailure(),
        frame.revision,
      );
    }
    return switch (_select(frame, _slot)) {
      null => WalletValue<D>.notLoaded(),
      Err(:final failure) => WalletValue<D>.unavailable(
        failure,
        frame.revision,
      ),
      Ok(:final value) when frame.stale => WalletValue<D>.stale(
        value,
        frame.revision,
      ),
      Ok(:final value) => WalletValue<D>.ready(value, frame.revision),
    };
  }

  @override
  Stream<WalletValue<D>> watch() {
    late final StreamController<WalletValue<D>> controller;
    late final _Subscriber<D> subscriber;
    controller = StreamController<WalletValue<D>>(
      onListen: () {
        // Register before reading, so no publication falls in between.
        subscriber = _Subscriber<D>(this, controller);
        _slot.listeners.add(subscriber);
        subscriber.emit(now);
        if (_owner.isClosed) {
          subscriber.close();
        } else {
          _onDemand?.call();
        }
      },
      onCancel: () => _slot.listeners.remove(subscriber),
    );
    return controller.stream;
  }
}

final class _Subscriber<D extends Object> implements _Listener {
  final _Projection<D> _projection;
  final StreamController<WalletValue<D>> _controller;
  WalletValue<D>? _last;

  _Subscriber(this._projection, this._controller);

  void emit(WalletValue<D> value) {
    final last = _last;
    if (last != null && last.samePublication(value)) return;
    _last = value;
    _controller.add(value);
  }

  @override
  void changed() => emit(_projection.now);

  @override
  void close() {
    _projection._slot.listeners.remove(this);
    emit(WalletValue<D>.closed());
    unawaited(_controller.close());
  }
}

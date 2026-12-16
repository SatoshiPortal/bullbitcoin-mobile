import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:bull_logger/bull_logger.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:primitives/primitives.dart';

import 'backup_storage.dart';
import 'backup_storage_failure.dart';

/// Dedicated persistent state for the selected folder and write receipts.
/// Treat the serialized value as opaque and do not log or sync it.
abstract interface class FolderGrantStore {
  /// Serializes operations across all instances, isolates and engines sharing
  /// this store. The lock must be released when the process dies.
  Future<T> exclusive<T>(Future<T> Function() operation);

  Future<String?> read();

  /// Atomically replaces the stored value, which holds every scope's grants.
  Future<void> write(String? state);
}

final class FolderBackupStorage implements BackupStorage {
  static const _channel = MethodChannel(
    'com.bullbitcoin.backup_storage/folder',
  );
  static const _ioDeadline = Duration(seconds: 30);
  static const _pickerDeadline = Duration(minutes: 2);

  final FolderGrantStore _store;

  /// Trees this process holds without any record: a discovery view, or a pick
  /// not yet recorded. They are never released while held.
  final Map<String, int> _held = {};

  /// Failure transitions only: the last failure logged for each kind of
  /// operation, until a success of that same kind.
  final Map<String, String> _failures = {};

  FolderBackupStorage(this._store);

  /// Opens one native folder selection without persisting permission or
  /// touching the journal. Closing it never releases configured grants.
  Future<Result<FolderSelection, BackupStorageFailure>> selectVaultFolder({
    required bool writable,
  }) => _run(
    _pickerDeadline,
    (expired) async {
      final picked = await _invokeMap('pickVaultFolder', null, {
        'writable': writable,
      });
      final folder = FolderSelection._(
        this,
        _FolderGrant(
          picked['token'] as String,
          picked['id'] as String,
          _newRevision(),
          {},
        ),
        picked['name'] as String?,
        picked['lease'] as String,
        writable,
      );
      // A channel result can still arrive after the caller's timeout. Drop
      // this lease without releasing any persisted grant on the same tree.
      if (expired()) {
        await folder.close();
        throw TimeoutException('Folder picker expired');
      }
      return folder;
    },
    exclusive: false,
    op: 'pickVaultFolder',
  );

  /// Lets a folder opened to read a vault hold a Data backup, once the caller
  /// verified what it read. It never touches the persisted grant: staging
  /// still records it, as for a folder written by this app.
  ///
  /// Refused, with a typed failure, for a selection that is not writable, that
  /// another storage or an earlier close made foreign, or in which no vault
  /// was read. The check of the read itself belongs to the caller; this call
  /// is made only after it.
  Result<void, BackupStorageFailure> promoteAfterVerifiedRead(
    FolderSelection folder,
  ) {
    if (!identical(folder._storage, this) || !folder.isCurrent) {
      return const Err(
        BackupStoragePromotionRefusedFailure(
          FolderPromotionRefusal.differentSelection,
        ),
      );
    }
    if (!folder._writable) {
      return const Err(
        BackupStoragePromotionRefusedFailure(
          FolderPromotionRefusal.notWritable,
        ),
      );
    }
    if (!folder._vaultRead) {
      return const Err(
        BackupStoragePromotionRefusedFailure(
          FolderPromotionRefusal.readNotVerified,
        ),
      );
    }
    folder._promoted = true;
    return const Ok(null);
  }

  /// Records the already chosen tree as a pending grant under the same lock
  /// used by the Data backup registry. The caller still has to commit or
  /// discard this pick, then reconcile against its own durable selection.
  Future<Result<StorageSession, BackupStorageFailure>> stageVaultFolder(
    FolderSelection folder, {
    required String scope,
  }) => _run(_ioDeadline, (expired) async {
    void admit() {
      if (!identical(folder._storage, this) || !folder.hasVerifiedVaultWrite) {
        throw _revoked;
      }
      if (expired()) throw TimeoutException('Folder promotion expired');
    }

    admit();
    final state = await _readState();
    final entry = state.entry(scope);
    if (entry.pending != null || entry.promotion != null) {
      throw const _FolderFailure(BackupStorageUnavailableFailure());
    }
    var grant = _FolderGrant(
      folder._selection.token,
      folder._selection.accountId,
      _newRevision(),
      entry.configured?.accountId == folder._selection.accountId
          ? Map.of(entry.configured?.receipts ?? const {})
          : {},
    );
    admit();
    entry.pending = grant;
    // Record the intent before Android takes a persisted URI so reconcile can
    // clean up if the process stops between the two steps.
    await _store.write(state.encode());
    try {
      admit();
      final bookmark = await _channel.invokeMethod<String>('persistSelection', {
        ...folder._arguments,
        'timeoutMs': expired.nativeTimeoutMs,
      });
      if (bookmark != null) {
        // iOS returns a bookmark in place of the ephemeral picker token. The
        // journal is the only durable holder of that permission.
        grant = _FolderGrant(
          bookmark,
          grant.accountId,
          grant.revision,
          grant.receipts,
        );
        admit();
        entry.pending = grant;
        await _store.write(state.encode());
      }
      admit();
    } on Exception {
      entry.pending = null;
      await _store.write(state.encode());
      await _releaseIfUnreferenced(state, grant.token);
      rethrow;
    }
    return _FolderSession(
      this,
      scope,
      _Slot.pending,
      grant,
      folder.account.displayName,
    );
  }, op: 'stageVaultFolder');

  @override
  BackupDestination get destination => BackupDestination.folder;

  @override
  Future<Result<StorageSession, BackupStorageFailure>> authorize({
    required bool interactive,
    String scope = '',
  }) {
    if (interactive) return _pickForScope(scope);
    return _run(op: 'authorize', _ioDeadline, (expired) async {
      final state = await _readState();
      if (expired()) throw TimeoutException('Folder authorization expired');
      final grant = state.scopes[scope]?.configured;
      if (grant == null) throw _authorizationRequired;
      final info = await _inspectGrant(state, grant, expired);
      return _FolderSession(
        this,
        scope,
        _Slot.configured,
        grant,
        info['name'] as String?,
      );
    });
  }

  Future<Map<Object?, Object?>> _inspectGrant(
    _FolderState state,
    _FolderGrant grant,
    _FolderDeadline expired, {
    bool renewalRequired = false,
  }) async {
    final info = await _invokeMap('inspect', grant.token, {
      'accountId': grant.accountId,
      'timeoutMs': expired.nativeTimeoutMs,
    });
    if (info['id'] != grant.accountId) throw _revoked;
    final renewed = _renewedToken(info, grant.token);
    if (renewed == null) {
      if (renewalRequired) throw _revoked;
      return info;
    }
    if (expired()) throw _revoked;
    final previous = grant.token;
    grant.token = renewed;
    try {
      // Under the grant-store lock: keep the slot, revision and receipts.
      await _store.write(state.encode());
    } on Exception {
      grant.token = previous;
      throw _revoked;
    }
    return info;
  }

  /// The user chooses outside every lock: the picker may stay open for
  /// minutes and must not block the other folder operations. The choice is
  /// then recorded as pending, identified by its revision, so the configured
  /// grant is never touched before [commitAuthorization].
  Future<Result<StorageSession, BackupStorageFailure>> _pickForScope(
    String scope,
  ) async {
    final picked = await _pick();
    if (picked is Err<Map<Object?, Object?>, BackupStorageFailure>) {
      return Err(picked.failure);
    }
    final pick = picked.fold(
      (value) => value,
      (_) => const <Object?, Object?>{},
    );
    final token = pick['token'] as String;
    _hold(token);
    // Held while the pick is recorded, and released however that ends.
    final recorded = await _run(
      op: 'record',
      _ioDeadline,
      (expired) => _recordPick(scope, pick, token, expired),
    ).whenComplete(() => _unhold(token));
    if (recorded is Err) await _releaseWhenFree(token);
    return recorded;
  }

  /// Records the pick as the scope's pending grant, inside the folder lock.
  Future<StorageSession> _recordPick(
    String scope,
    Map<Object?, Object?> pick,
    String token,
    _FolderDeadline expired,
  ) async {
    final state = await _readState();
    final entry = state.entry(scope);
    final configured = entry.configured;
    final previousPending = entry.pending;
    final accountId = pick['id'] as String;
    // The pick ran outside the lock: a release that completed since (the same
    // folder disconnected from another scope) would have revoked it.
    final info = await _invokeMap('inspect', token, {
      'accountId': accountId,
      'timeoutMs': expired.nativeTimeoutMs,
    });
    if (info['id'] != accountId) throw _revoked;
    final grant = _FolderGrant(
      _renewedToken(info, token) ?? token,
      accountId,
      _newRevision(),
      configured?.accountId == accountId
          ? Map.of(configured?.receipts ?? const {})
          : {},
    );
    entry.pending = grant;
    await _writePending(state, entry, previousPending, token, expired);
    if (previousPending != null && previousPending.token != token) {
      await _releaseIfUnreferenced(state, previousPending.token);
    }
    return _FolderSession(
      this,
      scope,
      _Slot.pending,
      grant,
      pick['name'] as String?,
    );
  }

  /// Writes the state with the new pending grant; a write that fails or
  /// expires puts the previous pending grant back and releases the new tree.
  Future<void> _writePending(
    _FolderState state,
    _ScopeGrants entry,
    _FolderGrant? previousPending,
    String token,
    _FolderDeadline expired,
  ) async {
    try {
      if (expired()) throw TimeoutException('Folder selection expired');
      await _store.write(state.encode());
    } on Exception {
      entry.pending = previousPending;
      await _releaseIfUnreferenced(state, token, except: token);
      rethrow;
    }
  }

  @override
  Future<Result<void, BackupStorageFailure>> commitAuthorization({
    String scope = '',
    required String pick,
  }) => _run(op: 'commit', _ioDeadline, (expired) async {
    final state = await _readState();
    final entry = state.scopes[scope];
    final pending = entry?.pending;
    if (entry == null ||
        pending == null ||
        pending.revision != pick ||
        entry.promotion != null) {
      // Replaced, dropped or already promoted: never promote another choice.
      throw _revoked;
    }
    if (expired()) throw TimeoutException('Folder commit expired');
    // The old grant stays recorded and usable: only the caller's own record
    // tells which of the two it selects.
    entry
      ..promotion = _Promotion(entry.configured)
      ..configured = pending
      ..pending = null;
    await _store.write(state.encode());
  });

  @override
  Future<Result<bool, BackupStorageFailure>> isAuthorizationPending({
    String scope = '',
    required String pick,
  }) => _run(op: 'pending', _ioDeadline, (expired) async {
    final state = await _readState();
    return state.scopes[scope]?.pending?.revision == pick;
  });

  @override
  Future<Result<void, BackupStorageFailure>> discardAuthorization({
    String scope = '',
    required String pick,
  }) => _run(op: 'discard', _ioDeadline, (expired) async {
    final state = await _readState();
    final entry = state.scopes[scope];
    final pending = entry?.pending;
    if (entry == null || pending == null || pending.revision != pick) return;
    if (expired()) throw TimeoutException('Folder discard expired');
    entry.pending = null;
    await _store.write(state.encode());
    await _releaseIfUnreferenced(state, pending.token);
  });

  @override
  Future<Result<void, BackupStorageFailure>> reconcileAuthorization({
    String scope = '',
    String? selectedAccount,
    Set<String> keepPicks = const {},
  }) => _run(op: 'reconcile', _ioDeadline, (expired) async {
    final state = await _readState();
    final entry = state.scopes[scope];
    final released = <String>[];
    var changed = false;
    if (entry != null) {
      final promotion = entry.promotion;
      final configured = entry.configured;
      if (promotion != null) {
        final promotedSelected =
            configured != null &&
            _accountHash(configured.accountId) == selectedAccount;
        if (promotedSelected) {
          // The record selects the new choice: the old grant is not needed.
          final previous = promotion.previous;
          if (previous != null) released.add(previous.token);
        } else {
          // The record still selects the old grant (or nothing): the
          // interrupted promotion never took effect.
          if (configured != null) released.add(configured.token);
          entry.configured = promotion.previous;
        }
        entry.promotion = null;
        changed = true;
      }
      final pending = entry.pending;
      if (pending != null && !keepPicks.contains(pending.revision)) {
        // No staged intent of the caller refers to it: nobody can confirm it.
        released.add(pending.token);
        entry.pending = null;
        changed = true;
      }
    }
    if (changed) {
      if (expired()) throw TimeoutException('Folder reconcile expired');
      await _store.write(state.encode());
      for (final token in released) {
        await _releaseIfUnreferenced(state, token);
      }
    }
  });

  @override
  Future<Result<StorageReadSession, BackupStorageFailure>>
  authorizeForDiscovery() async {
    final picked = await _pick(discovery: true);
    if (picked is Err<Map<Object?, Object?>, BackupStorageFailure>) {
      return Err(picked.failure);
    }
    final pick = picked.fold(
      (value) => value,
      (_) => const <Object?, Object?>{},
    );
    final token = pick['token'] as String;
    // Held until the view is closed: other views of the same tree, and a
    // scope configuring it meanwhile, keep it alive.
    _hold(token);
    final opened = await _run(_ioDeadline, (expired) async {
      final grant = _FolderGrant(
        token,
        pick['id'] as String,
        _newRevision(),
        {},
      );
      // The store, the receipts and every configured grant are untouched:
      // this pick only names the folder this discovery reads.
      if (expired()) throw TimeoutException('Folder selection expired');
      return _FolderDiscoverySession(this, grant, pick['name'] as String?);
    });
    if (opened is Err) {
      _unhold(token);
      await _releaseWhenFree(token);
    }
    return opened;
  }

  Future<Result<Map<Object?, Object?>, BackupStorageFailure>> _pick({
    bool discovery = false,
  }) => _run(
    _pickerDeadline,
    (_) => _invokeMap('pick', null, {
      'purpose': discovery ? 'discovery' : 'configuration',
    }),
    exclusive: false,
    op: 'pick',
  );

  Future<_FolderState> _readState() async {
    final state = await _store.read();
    return state == null ? _FolderState() : _FolderState.decode(state);
  }

  void _hold(String token) => _held[token] = (_held[token] ?? 0) + 1;

  void _unhold(String token) {
    final count = (_held[token] ?? 1) - 1;
    if (count <= 0) {
      _held.remove(token);
    } else {
      _held[token] = count;
    }
  }

  /// Releases a tree permission only when no scope (configured, pending or
  /// awaiting its promotion's outcome) and no view of this process still
  /// names it. Best effort: the state is already consistent.
  Future<void> _releaseIfUnreferenced(
    _FolderState state,
    String token, {
    String? except,
  }) async {
    if (state.references(token)) return;
    final holds = (_held[token] ?? 0) - (except == token ? 1 : 0);
    if (holds > 0) return;
    try {
      await _channel.invokeMethod<void>('release', {'token': token});
    } on PlatformException {
      // The permission is gone, or cannot be released now: nothing refers to
      // it, so leaving it costs a persisted entry at most.
    }
  }

  /// Releases [token] if nothing refers to it, taking the lock itself. Best
  /// effort, for paths that could not record it.
  Future<void> _releaseWhenFree(String token) async {
    await _run(_ioDeadline, (_) async {
      await _releaseIfUnreferenced(await _readState(), token);
    });
  }

  Future<Result<T, BackupStorageFailure>> _run<T>(
    Duration deadline,
    Future<T> Function(_FolderDeadline expired) operation, {
    bool exclusive = true,
    String op = 'storage',
  }) async {
    final expired = _FolderDeadline(deadline);
    Future<T> guarded() {
      if (expired()) throw TimeoutException('Folder operation expired');
      return operation(expired);
    }

    try {
      final result = await (exclusive ? _store.exclusive(guarded) : guarded())
          .timeout(
            deadline,
            onTimeout: () {
              expired.timedOut = true;
              throw TimeoutException('Folder operation expired');
            },
          );
      // Recovery is a success of the same kind of operation that failed: a
      // reconciliation succeeding says nothing about a failing write.
      if (_failures.remove(op) != null) {
        log.fine('backup_storage.folder.recovered op=$op');
      }
      return Ok(result);
    } on _FolderFailure catch (error) {
      _logFailure(op, error.failure.runtimeType);
      return Err(error.failure);
    } on TimeoutException {
      _logFailure(op, BackupStorageUnavailableFailure, cause: 'timeout');
      return Err(const BackupStorageUnavailableFailure());
    } on MissingPluginException {
      _logFailure(op, BackupStorageUnavailableFailure, cause: 'missing_plugin');
      return Err(const BackupStorageUnavailableFailure(retryable: false));
    } on PlatformException catch (error) {
      _logFailure(
        op,
        BackupStorageFailure,
        cause: 'platform',
        code: _knownCodes.contains(error.code) ? error.code : 'other',
      );
      return Err(switch (error.code) {
        'authorizationRequired' =>
          const BackupStorageAuthorizationRequiredFailure(),
        'cancelled' => const BackupStorageCancelledFailure(),
        'permissionRevoked' ||
        'bookmarkStale' => const BackupStoragePermissionRevokedFailure(),
        'quotaExceeded' => const BackupStorageQuotaExceededFailure(),
        'notFound' => const BackupStorageNotFoundFailure(),
        'tooLarge' => const BackupStorageTooLargeFailure(),
        'unavailable' => const BackupStorageUnavailableFailure(),
        _ => const BackupStorageUnexpectedFailure(),
      });
    } on Exception catch (error) {
      _logFailure(
        op,
        BackupStorageUnexpectedFailure,
        cause: error.runtimeType.toString(),
      );
      return Err(const BackupStorageUnexpectedFailure());
    }
  }

  /// Fixed codes the native plugin answers with; anything else is `other`.
  static const _knownCodes = {
    'authorizationRequired',
    'cancelled',
    'permissionRevoked',
    'bookmarkStale',
    'quotaExceeded',
    'notFound',
    'tooLarge',
    'unavailable',
    'unexpected',
  };

  /// Only types and the native error code: never a name, URI, account or
  /// token. Logged on a transition into a failure, not on each repetition; a
  /// cancelled choice is the user's, not a failure.
  void _logFailure(String op, Type failure, {String? cause, String? code}) {
    if (code == 'cancelled') return;
    final message =
        'backup_storage.folder.failed op=$op failure=$failure'
        '${cause == null ? '' : ' cause=$cause'}'
        '${code == null ? '' : ' code=$code'}';
    if (_failures[op] == message) return;
    _failures[op] = message;
    log.warning(message);
  }

  static String _newRevision() {
    final random = Random.secure();
    return base64Url.encode(List.generate(16, (_) => random.nextInt(256)));
  }
}

final class _FolderDeadline {
  final Duration _duration;
  final Stopwatch _elapsed = Stopwatch()..start();
  bool timedOut = false;

  _FolderDeadline(this._duration);

  bool call() => timedOut || _elapsed.elapsed >= _duration;

  int get nativeTimeoutMs {
    // Allow the platform response to cross back before the Dart timeout.
    final remaining = (_duration - _elapsed.elapsed).inMilliseconds - 500;
    if (timedOut || remaining <= 0) {
      throw TimeoutException('Folder operation expired');
    }
    return remaining;
  }
}

/// Shared read capabilities of one folder grant. A discovery view holds a
/// temporary grant; a session holds the configured one.
abstract base class _FolderView implements StorageReadSession {
  static const _maxBackupBytes = 4 * 1024 * 1024;

  final FolderBackupStorage _storage;
  final _FolderGrant _selection;
  @override
  final StorageAccount account;
  bool _disposed = false;
  final _boundedReadLimits = <String, int>{};
  String? get _lease => null;

  Map<String, Object?> get _arguments => {
    'token': _selection.token,
    'accountId': _selection.accountId,
    'lease': ?_lease,
  };

  _FolderView(
    this._storage,
    this._selection,
    String? name, {
    String? pendingPick,
  }) : account = StorageAccount(
         id: _accountHash(_selection.accountId),
         displayName: name,
         pendingPick: pendingPick,
       );

  /// Drops this view. A discovery view cannot read or list afterwards.
  void dispose() => _disposed = true;

  @override
  Future<Result<StorageListing, BackupStorageFailure>> listBounded({
    required String mimeType,
    required int maxObjects,
    String? namePrefix,
  }) => _listBounded(maxObjects, '.bullmeta', namePrefix: namePrefix);

  Future<Result<StorageListing, BackupStorageFailure>> _listBounded(
    int maxObjects,
    String extension, {
    String? namePrefix,
  }) => _run('list', (grant, expired, _) async {
    RangeError.checkValueInInterval(maxObjects, 1, 0x7fffffff, 'maxObjects');
    final page = await grant.call(
      (token) => _invokeMap('listBounded', token, {
        'accountId': grant.accountId,
        'lease': ?_lease,
        'maxObjects': maxObjects,
        'timeoutMs': expired.nativeTimeoutMs,
      }),
    );
    final entries = page['objects'] as List<Object?>;
    if (entries.length > maxObjects) throw const FormatException();
    final objects = <StoredObject>[];
    for (final entry in entries.cast<Map<Object?, Object?>>()) {
      if (expired()) throw TimeoutException('Folder listing expired');
      final name = entry['name'] as String;
      if (name.endsWith(extension) &&
          (namePrefix == null || name.startsWith(namePrefix))) {
        objects.add(_object(entry, Durability.pending));
      }
    }
    _boundedReadLimits
      ..clear()
      ..addEntries(objects.map((object) => MapEntry(object.id, maxObjects)));
    return (objects: objects, truncated: page['truncated'] as bool);
  });

  @override
  Future<Result<Uint8List, BackupStorageFailure>> read(
    StoredObject object, {
    required int maxBytes,
  }) => _run(
    'read',
    (grant, expired, _) => _read(
      grant,
      _nativeId(object),
      maxBytes,
      expired,
      maxObjects: _boundedReadLimits[object.id],
    ),
  );

  Future<Result<T, BackupStorageFailure>> _run<T>(
    String op,
    Future<T> Function(
      _FolderGrant grant,
      _FolderDeadline expired,
      _FolderState state,
    )
    operation,
  );

  Future<Uint8List> _read(
    _FolderGrant grant,
    String id,
    int maxBytes,
    _FolderDeadline expired, {
    int? maxObjects,
  }) async {
    if (maxBytes < 0) {
      throw const _FolderFailure(BackupStorageTooLargeFailure());
    }
    final bytes = await grant.call(
      (token) => FolderBackupStorage._channel.invokeMethod<Uint8List>('read', {
        'token': token,
        'accountId': grant.accountId,
        'id': id,
        'maxBytes': maxBytes,
        'maxObjects': ?maxObjects,
        'lease': ?_lease,
        'timeoutMs': expired.nativeTimeoutMs,
      }),
    );
    if (bytes == null) throw const FormatException();
    if (bytes.length > maxBytes) {
      throw const _FolderFailure(BackupStorageTooLargeFailure());
    }
    return bytes;
  }

  String get _idPrefix => '${account.id}:';

  String _nativeId(StoredObject object) {
    final prefix = _idPrefix;
    if (!object.id.startsWith(prefix)) {
      throw const _FolderFailure(BackupStorageNotFoundFailure());
    }
    return object.id.substring(prefix.length);
  }

  StoredObject _object(Map<Object?, Object?> info, Durability durability) =>
      StoredObject(
        id: '$_idPrefix${info['id'] as String}',
        name: info['name'] as String,
        size: info['size'] as int?,
        modifiedAt: switch (info['modifiedMs']) {
          final int ms => DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true),
          _ => null,
        },
        durability: durability,
      );
}

/// An opaque per-picker grant. It does not own the OS grant of any backup
/// already configured in this folder, even if both refer to the same tree.
final class FolderSelection extends _FolderView {
  static const maxEntries = 128;
  static const maxVaultBytes = 2 * 1024 * 1024;

  @override
  final String _lease;
  final bool _writable;
  bool _vaultWritten = false;
  bool _vaultRead = false;
  bool _promoted = false;

  FolderSelection._(
    super._storage,
    super._selection,
    super.name,
    this._lease,
    this._writable,
  );

  bool get isCurrent => !_disposed;
  bool get hasVerifiedVaultWrite => isCurrent && (_vaultWritten || _promoted);

  @override
  Future<Result<Uint8List, BackupStorageFailure>> read(
    StoredObject object, {
    required int maxBytes,
  }) async {
    final result = await super.read(object, maxBytes: maxBytes);
    if (result is Ok && object.name.endsWith('_encrypted_vault.json')) {
      _vaultRead = true;
    }
    return result;
  }

  Future<Result<StorageListing, BackupStorageFailure>> listVaults() =>
      _listBounded(maxEntries, '_encrypted_vault.json');

  @override
  Future<Result<List<StoredObject>, BackupStorageFailure>> list({
    required String mimeType,
    String? namePrefix,
  }) async =>
      (await listBounded(
        mimeType: mimeType,
        maxObjects: maxEntries,
        namePrefix: namePrefix,
      )).fold(
        (page) => page.truncated
            ? const Err(BackupStorageUnavailableFailure())
            : Ok(page.objects),
        Err.new,
      );

  @override
  Future<Result<StorageListing, BackupStorageFailure>> listBounded({
    required String mimeType,
    required int maxObjects,
    String? namePrefix,
  }) => super.listBounded(
    mimeType: mimeType,
    maxObjects: min(maxEntries, maxObjects),
    namePrefix: namePrefix,
  );

  Future<Result<void, BackupStorageFailure>> writeVault({
    required String name,
    required Uint8List bytes,
  }) {
    if (bytes.length > maxVaultBytes) {
      return Future.value(const Err(BackupStorageTooLargeFailure()));
    }
    final expected = Uint8List.fromList(bytes);
    return _run('writeVault', (grant, expired, _) async {
      if (!_writable || !name.endsWith('_encrypted_vault.json')) {
        throw _revoked;
      }
      // After an ambiguous write, only exact readback can settle this name.
      // Never overwrite an existing file, even if its name matches.
      final page = await _invokeMap('listBounded', grant.token, {
        ..._arguments,
        'maxObjects': maxEntries,
        'timeoutMs': expired.nativeTimeoutMs,
      });
      if (page['truncated'] != false) {
        throw const _FolderFailure(BackupStorageUnavailableFailure());
      }
      final existing = (page['objects'] as List<Object?>)
          .cast<Map<Object?, Object?>>()
          .where((entry) => entry['name'] == name)
          .toList();
      if (expired() || !isCurrent) throw _revoked;
      final entry = switch (existing) {
        [] => await _invokeMap('create', grant.token, {
          ..._arguments,
          'name': name,
          'mimeType': 'application/json',
          'bytes': expected,
          'timeoutMs': expired.nativeTimeoutMs,
        }),
        [final entry] => entry,
        _ => throw const _FolderFailure(BackupStorageUnavailableFailure()),
      };
      final actual = await _read(
        grant,
        entry['id'] as String,
        expected.length,
        expired,
        maxObjects: maxEntries,
      );
      if (!listEquals(actual, expected)) {
        throw const _FolderFailure(BackupStorageUnavailableFailure());
      }
      if (expired() || !isCurrent) throw _revoked;
      _vaultWritten = true;
    });
  }

  @override
  Future<void> close() async {
    if (_disposed) return;
    dispose();
    await _storage._run(
      FolderBackupStorage._ioDeadline,
      (_) async {
        await FolderBackupStorage._channel.invokeMethod<void>(
          'closeSelection',
          _arguments,
        );
      },
      exclusive: false,
      op: 'closeSelection',
    );
  }

  @override
  Future<Result<T, BackupStorageFailure>> _run<T>(
    String op,
    Future<T> Function(_FolderGrant, _FolderDeadline, _FolderState) operation,
  ) => _storage._run(
    FolderBackupStorage._ioDeadline,
    (expired) async {
      if (!isCurrent) throw _revoked;
      final value = await operation(_selection, expired, _FolderState());
      if (!isCurrent) throw _revoked;
      return value;
    },
    exclusive: false,
    op: op,
  );
}

final class _FolderSession extends _FolderView implements StorageSession {
  static const _extension = '.bullmeta';
  static const _maxReceiptReads = 32;
  static const _maxReceiptBytes = 16 * 1024 * 1024;
  static const _receiptBudgetExhausted = _FolderFailure(
    BackupStorageUnavailableFailure(),
  );

  final String _scope;
  final _Slot _slot;

  _FolderSession(
    super._storage,
    this._scope,
    this._slot,
    super._selection,
    super.name,
  ) : super(pendingPick: _slot == _Slot.pending ? _selection.revision : null);

  @override
  Future<Result<List<StoredObject>, BackupStorageFailure>> list({
    required String mimeType,
    String? namePrefix,
  }) => _run('list', (grant, expired, _) async {
    final entries = await grant.call(
      (token) =>
          FolderBackupStorage._channel.invokeListMethod<Object?>('list', {
            'token': token,
            'accountId': grant.accountId,
            'timeoutMs': expired.nativeTimeoutMs,
          }),
    );
    if (entries == null) throw const FormatException();
    final result = <StoredObject>[];
    var reads = 0;
    var remaining = _maxReceiptBytes;
    for (final entry in entries.cast<Map<Object?, Object?>>()) {
      final name = entry['name'] as String;
      if (!name.endsWith(_extension) ||
          (namePrefix != null && !name.startsWith(namePrefix))) {
        continue;
      }

      final receipt = grant.receipts[entry['id']];
      var durability = Durability.pending;
      if (receipt != null) {
        if (expired()) throw TimeoutException('Folder listing expired');
        if (reads == _maxReceiptReads || remaining == 0) {
          throw _receiptBudgetExhausted;
        }
        reads++;
        final limit = min(remaining, _FolderView._maxBackupBytes);
        try {
          final bytes = await _read(
            grant,
            entry['id'] as String,
            limit,
            expired,
          );
          remaining -= bytes.length;
          if (sha256.convert(bytes).toString() == receipt) {
            durability = Durability.durable;
          }
        } on PlatformException catch (error) {
          if (error.code == 'notFound') continue;
          if (error.code != 'tooLarge') rethrow;
          // A provider may have streamed the whole budget before rejecting
          // this file. Do not spend that budget again on a later receipt.
          if (limit < _FolderView._maxBackupBytes) {
            throw _receiptBudgetExhausted;
          }
          remaining -= limit;
        }
      }
      result.add(_object(entry, durability));
    }
    return result;
  });

  @override
  Future<Result<StoredObject, BackupStorageFailure>> create({
    required String name,
    required String mimeType,
    required Uint8List bytes,
  }) {
    final expected = bytes.length <= _FolderView._maxBackupBytes
        ? Uint8List.fromList(bytes)
        : null;
    return _run('create', (grant, expired, state) async {
      if (expected == null) {
        throw const _FolderFailure(BackupStorageTooLargeFailure());
      }
      final entry = await grant.call(
        (token) => _invokeMap('create', token, {
          'accountId': grant.accountId,
          'name': name,
          'mimeType': mimeType,
          'bytes': expected,
          'timeoutMs': expired.nativeTimeoutMs,
        }),
      );
      if (expired()) throw TimeoutException('Folder write expired');
      final id = entry['id'] as String;
      final actual = await _read(grant, id, expected.length, expired);
      if (!listEquals(actual, expected)) {
        throw const _FolderFailure(BackupStorageUnavailableFailure());
      }
      if (expired()) throw TimeoutException('Folder verification expired');
      grant.receipts[id] = sha256.convert(expected).toString();
      await _storage._store.write(state.encode());
      return _object(entry, Durability.durable);
    });
  }

  @override
  Future<Result<void, BackupStorageFailure>> delete(StoredObject object) =>
      _run('delete', (grant, expired, state) async {
        final id = _nativeId(object);
        await grant.call(
          (token) => FolderBackupStorage._channel.invokeMethod<void>('delete', {
            'token': token,
            'accountId': grant.accountId,
            'id': id,
            'timeoutMs': expired.nativeTimeoutMs,
          }),
        );
        if (grant.receipts.remove(id) != null) {
          await _storage._store.write(state.encode());
        }
      });

  @override
  Future<Result<void, BackupStorageFailure>> disconnect() =>
      _run('disconnect', (grant, _, state) async {
        // The record goes first: a failure after it leaks a permission, never
        // a record naming a released one.
        state.entry(_scope).clear(_slot);
        await _storage._store.write(state.encode());
        await _storage._releaseIfUnreferenced(state, grant.token);
        dispose();
      });

  @override
  Future<void> close() async {
    dispose();
  }

  @override
  Future<Result<T, BackupStorageFailure>> _run<T>(
    String op,
    Future<T> Function(
      _FolderGrant grant,
      _FolderDeadline expired,
      _FolderState state,
    )
    operation,
  ) => _storage._run(op: op, FolderBackupStorage._ioDeadline, (expired) async {
    if (_disposed) throw _authorizationRequired;
    final state = await _storage._readState();
    final current = state.scopes[_scope]?.slot(_slot);
    if (current == null || current.revision != _selection.revision) {
      throw _revoked;
    }
    if (_disposed) throw _authorizationRequired;
    if (expired()) throw TimeoutException('Folder operation expired');
    current.renew = () async {
      if (_disposed || expired()) throw _revoked;
      await _storage._inspectGrant(
        state,
        current,
        expired,
        renewalRequired: true,
      );
      if (_disposed || expired()) throw _revoked;
    };
    return operation(current, expired, state);
  });
}

/// Reads a folder the user picked for restore discovery. The pick is never
/// written to the grant store, so the configured destination and its receipts
/// stay exactly as they were.
final class _FolderDiscoverySession extends _FolderView {
  static const _extension = '.bullmeta';

  bool _closed = false;

  _FolderDiscoverySession(super._storage, super._selection, super.name);

  @override
  Future<Result<List<StoredObject>, BackupStorageFailure>> list({
    required String mimeType,
    String? namePrefix,
  }) => _run('list', (grant, expired, _) async {
    final entries = await FolderBackupStorage._channel
        .invokeListMethod<Object?>('list', {
          'token': grant.token,
          'accountId': grant.accountId,
          'timeoutMs': expired.nativeTimeoutMs,
        });
    if (entries == null) throw const FormatException();
    final result = <StoredObject>[];
    for (final entry in entries.cast<Map<Object?, Object?>>()) {
      final name = entry['name'] as String;
      if (!name.endsWith(_extension) ||
          (namePrefix != null && !name.startsWith(namePrefix))) {
        continue;
      }
      if (expired()) throw TimeoutException('Folder listing expired');
      // No receipts: discovery never proves the durability of a foreign copy.
      result.add(_object(entry, Durability.pending));
    }
    return result;
  });

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    dispose();
    // Releasing a temporary pick is best effort: the store is never written
    // here, so a failure leaves nothing inconsistent. A scope may have adopted
    // this exact folder meanwhile, configured or pending.
    _storage._unhold(_selection.token);
    await _storage._run(FolderBackupStorage._ioDeadline, (_) async {
      await _storage._releaseIfUnreferenced(
        await _storage._readState(),
        _selection.token,
      );
    });
  }

  @override
  Future<Result<T, BackupStorageFailure>> _run<T>(
    String op,
    Future<T> Function(
      _FolderGrant grant,
      _FolderDeadline expired,
      _FolderState state,
    )
    operation,
  ) => _storage._run(op: op, FolderBackupStorage._ioDeadline, (expired) async {
    if (_disposed) throw _authorizationRequired;
    if (expired()) throw TimeoutException('Folder operation expired');
    // Discovery never writes: its state is a throwaway.
    return operation(_selection, expired, _FolderState());
  });
}

enum _Slot { configured, pending }

/// The persisted value: per scope, the configured grant and the choice still
/// waiting for its confirmation.
final class _FolderState {
  final Map<String, _ScopeGrants> scopes;

  _FolderState([Map<String, _ScopeGrants>? scopes]) : scopes = scopes ?? {};

  factory _FolderState.decode(String state) {
    final data = jsonDecode(state) as Map<String, dynamic>;
    final scopes = data['scopes'] as Map<String, dynamic>? ?? const {};
    return _FolderState({
      for (final MapEntry(:key, :value) in scopes.entries)
        key: _ScopeGrants.decode(value as Map<String, dynamic>),
    });
  }

  _ScopeGrants entry(String scope) =>
      scopes.putIfAbsent(scope, _ScopeGrants.new);

  bool references(String token) => scopes.values.any(
    (entry) =>
        entry.configured?.token == token ||
        entry.pending?.token == token ||
        entry.promotion?.previous?.token == token,
  );

  String encode() => jsonEncode({
    'scopes': {
      for (final MapEntry(:key, :value) in scopes.entries)
        if (!value.isEmpty) key: value.toJson(),
    },
  });
}

/// A pick promoted to configured whose caller has not yet recorded the
/// choice: [previous] (possibly none) is kept until it is known which of the
/// two the caller's record selects.
final class _Promotion {
  final _FolderGrant? previous;

  const _Promotion(this.previous);
}

String _accountHash(String accountId) =>
    sha256.convert(utf8.encode(accountId)).toString();

final class _ScopeGrants {
  _FolderGrant? configured;
  _FolderGrant? pending;
  _Promotion? promotion;

  _ScopeGrants();

  factory _ScopeGrants.decode(Map<String, dynamic> data) => _ScopeGrants()
    ..configured = switch (data['configured']) {
      final Map<String, dynamic> grant => _FolderGrant.decode(grant),
      _ => null,
    }
    ..pending = switch (data['pending']) {
      final Map<String, dynamic> grant => _FolderGrant.decode(grant),
      _ => null,
    }
    ..promotion = switch (data['promotion']) {
      final Map<String, dynamic> promotion => _Promotion(
        switch (promotion['previous']) {
          final Map<String, dynamic> grant => _FolderGrant.decode(grant),
          _ => null,
        },
      ),
      _ => null,
    };

  bool get isEmpty =>
      configured == null && pending == null && promotion == null;

  _FolderGrant? slot(_Slot slot) => switch (slot) {
    _Slot.configured => configured,
    _Slot.pending => pending,
  };

  void clear(_Slot slot) {
    switch (slot) {
      case _Slot.configured:
        configured = null;
      case _Slot.pending:
        pending = null;
    }
  }

  Map<String, Object?> toJson() => {
    if (configured case final grant?) 'configured': grant.toJson(),
    if (pending case final grant?) 'pending': grant.toJson(),
    if (promotion case final promotion?)
      'promotion': {'previous': promotion.previous?.toJson()},
  };
}

final class _FolderGrant {
  String token;
  final String accountId;
  final String revision;
  final Map<String, String> receipts;
  Future<void> Function()? renew;

  _FolderGrant(this.token, this.accountId, this.revision, this.receipts);

  Future<T> call<T>(Future<T> Function(String token) invoke) async {
    try {
      return await invoke(token);
    } on PlatformException catch (error) {
      final renew = this.renew;
      if (error.code != 'bookmarkStale' || renew == null) rethrow;
      await renew();
      // Native reports bookmarkStale before any mutation. Never replay an
      // entire higher-level operation (which may already have published).
      return invoke(token);
    }
  }

  factory _FolderGrant.decode(Map<String, dynamic> data) => _FolderGrant(
    data['token'] as String,
    data['accountId'] as String,
    data['revision'] as String,
    Map<String, String>.from(data['receipts'] as Map),
  );

  Map<String, Object?> toJson() => {
    'token': token,
    'accountId': accountId,
    'revision': revision,
    'receipts': receipts,
  };
}

final class _FolderFailure implements Exception {
  final BackupStorageFailure failure;

  const _FolderFailure(this.failure);
}

const _authorizationRequired = _FolderFailure(
  BackupStorageAuthorizationRequiredFailure(),
);
const _revoked = _FolderFailure(BackupStoragePermissionRevokedFailure());

String? _renewedToken(Map<Object?, Object?> info, String previous) {
  final token = info['renewedToken'];
  if (token == null) return null;
  if (token is! String || token.isEmpty || token == previous) throw _revoked;
  return token;
}

Future<Map<Object?, Object?>> _invokeMap(
  String method,
  String? token, [
  Map<String, Object?> args = const {},
]) async {
  final result = await FolderBackupStorage._channel
      .invokeMapMethod<Object?, Object?>(method, {'token': token, ...args});
  if (result == null) throw const FormatException();
  return result;
}

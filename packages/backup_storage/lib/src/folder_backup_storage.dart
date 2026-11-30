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

  FolderBackupStorage(this._store);

  @override
  BackupDestination get destination => BackupDestination.folder;

  @override
  Future<Result<StorageSession, BackupStorageFailure>> authorize({
    required bool interactive,
    String scope = '',
  }) {
    if (interactive) return _pickForScope(scope);
    return _run(_ioDeadline, (expired) async {
      final state = await _readState();
      if (expired()) throw TimeoutException('Folder authorization expired');
      final grant = state.scopes[scope]?.configured;
      if (grant == null) throw _authorizationRequired;
      final info = await _invokeMap('inspect', grant.token);
      if (info['id'] != grant.accountId) throw _revoked;
      return _FolderSession(
        this,
        scope,
        _Slot.configured,
        grant,
        info['name'] as String?,
      );
    });
  }

  /// The user chooses outside every lock: the picker may stay open for
  /// minutes and must not block the other folder operations. The choice is
  /// then recorded as pending, so the configured grant is never touched
  /// before [commitAuthorization].
  Future<Result<StorageSession, BackupStorageFailure>> _pickForScope(
    String scope,
  ) async {
    final Map<Object?, Object?> pick;
    switch (await _pick()) {
      case Ok(:final value):
        pick = value;
      case Err(:final failure):
        return Err(failure);
    }
    return _run(_ioDeadline, (expired) async {
      final state = await _readState();
      final entry = state.entry(scope);
      final configured = entry.configured;
      final previousPending = entry.pending;
      final token = pick['token'] as String;
      final accountId = pick['id'] as String;
      // The pick ran outside the lock: a release that completed since (the
      // same folder disconnected from another scope) would have revoked it.
      final info = await _invokeMap('inspect', token);
      if (info['id'] != accountId) throw _revoked;
      final grant = _FolderGrant(
        token,
        accountId,
        _newRevision(),
        configured?.accountId == accountId
            ? Map.of(configured?.receipts ?? const {})
            : {},
      );
      entry.pending = grant;
      try {
        if (expired()) throw TimeoutException('Folder selection expired');
        await _store.write(state.encode());
      } on Exception {
        entry.pending = previousPending;
        await _releaseIfUnreferenced(state, token);
        rethrow;
      }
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
    });
  }

  @override
  Future<Result<void, BackupStorageFailure>> commitAuthorization({
    String scope = '',
  }) => _run(_ioDeadline, (expired) async {
    final state = await _readState();
    final entry = state.scopes[scope];
    final pending = entry?.pending;
    if (entry == null || pending == null) return;
    if (expired()) throw TimeoutException('Folder commit expired');
    final previous = entry.configured;
    entry
      ..configured = pending
      ..pending = null;
    await _store.write(state.encode());
    if (previous != null) await _releaseIfUnreferenced(state, previous.token);
  });

  @override
  Future<Result<void, BackupStorageFailure>> discardAuthorization({
    String scope = '',
  }) => _run(_ioDeadline, (expired) async {
    final state = await _readState();
    final entry = state.scopes[scope];
    final pending = entry?.pending;
    if (entry == null || pending == null) return;
    if (expired()) throw TimeoutException('Folder discard expired');
    entry.pending = null;
    await _store.write(state.encode());
    await _releaseIfUnreferenced(state, pending.token);
  });

  @override
  Future<Result<StorageReadSession, BackupStorageFailure>>
  authorizeForDiscovery() async {
    final Map<Object?, Object?> pick;
    switch (await _pick()) {
      case Ok(:final value):
        pick = value;
      case Err(:final failure):
        return Err(failure);
    }
    return _run(_ioDeadline, (expired) async {
      final grant = _FolderGrant(
        pick['token'] as String,
        pick['id'] as String,
        _newRevision(),
        {},
      );
      // The store, the receipts and every configured grant are untouched:
      // this pick only names the folder this discovery reads.
      if (expired()) {
        await _releaseIfUnreferenced(await _readState(), grant.token);
        throw TimeoutException('Folder selection expired');
      }
      return _FolderDiscoverySession(this, grant, pick['name'] as String?);
    });
  }

  Future<Result<Map<Object?, Object?>, BackupStorageFailure>> _pick() =>
      _run(_pickerDeadline, (_) => _invokeMap('pick', null), exclusive: false);

  Future<_FolderState> _readState() async {
    final state = await _store.read();
    return state == null ? _FolderState() : _FolderState.decode(state);
  }

  /// Releases a tree permission only when no scope, configured or pending,
  /// still names it. Best effort: the state is already consistent.
  Future<void> _releaseIfUnreferenced(_FolderState state, String token) async {
    if (state.references(token)) return;
    try {
      await _channel.invokeMethod<void>('release', {'token': token});
    } on PlatformException {
      // The permission is gone, or cannot be released now: nothing refers to
      // it, so leaving it costs a persisted entry at most.
    }
  }

  Future<Result<T, BackupStorageFailure>> _run<T>(
    Duration deadline,
    Future<T> Function(bool Function() expired) operation, {
    bool exclusive = true,
  }) async {
    final elapsed = Stopwatch()..start();
    var timedOut = false;
    bool expired() => timedOut || elapsed.elapsed >= deadline;
    Future<T> guarded() {
      if (expired()) throw TimeoutException('Folder operation expired');
      return operation(expired);
    }

    try {
      final result = await (exclusive ? _store.exclusive(guarded) : guarded())
          .timeout(
            deadline,
            onTimeout: () {
              timedOut = true;
              throw TimeoutException('Folder operation expired');
            },
          );
      return Ok(result);
    } on _FolderFailure catch (error) {
      _logFailure(error.failure.runtimeType);
      return Err(error.failure);
    } on TimeoutException {
      _logFailure(BackupStorageUnavailableFailure, cause: 'timeout');
      return Err(const BackupStorageUnavailableFailure());
    } on MissingPluginException {
      _logFailure(BackupStorageUnavailableFailure, cause: 'missing_plugin');
      return Err(const BackupStorageUnavailableFailure(retryable: false));
    } on PlatformException catch (error) {
      _logFailure(
        BackupStorageFailure,
        cause: 'platform',
        code: _knownCodes.contains(error.code) ? error.code : 'other',
      );
      return Err(switch (error.code) {
        'authorizationRequired' =>
          const BackupStorageAuthorizationRequiredFailure(),
        'cancelled' => const BackupStorageCancelledFailure(),
        'permissionRevoked' => const BackupStoragePermissionRevokedFailure(),
        'quotaExceeded' => const BackupStorageQuotaExceededFailure(),
        'notFound' => const BackupStorageNotFoundFailure(),
        'tooLarge' => const BackupStorageTooLargeFailure(),
        'unavailable' => const BackupStorageUnavailableFailure(),
        _ => const BackupStorageUnexpectedFailure(),
      });
    } on Exception catch (error) {
      _logFailure(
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
    'quotaExceeded',
    'notFound',
    'tooLarge',
    'unavailable',
    'unexpected',
  };

  /// Only types and the native error code: never a name, URI, account or
  /// token.
  static void _logFailure(Type failure, {String? cause, String? code}) =>
      log.warning(
        'backup_storage.folder.failed failure=$failure'
        '${cause == null ? '' : ' cause=$cause'}'
        '${code == null ? '' : ' code=$code'}',
      );

  static String _newRevision() {
    final random = Random.secure();
    return base64Url.encode(List.generate(16, (_) => random.nextInt(256)));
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

  _FolderView(this._storage, this._selection, String? name)
    : account = StorageAccount(
        id: sha256.convert(utf8.encode(_selection.accountId)).toString(),
        displayName: name,
      );

  /// Drops this view. A discovery view cannot read or list afterwards.
  void dispose() => _disposed = true;

  @override
  Future<Result<Uint8List, BackupStorageFailure>> read(
    StoredObject object, {
    required int maxBytes,
  }) => _run((grant, _, _) => _read(grant, _nativeId(object), maxBytes));

  Future<Result<T, BackupStorageFailure>> _run<T>(
    Future<T> Function(
      _FolderGrant grant,
      bool Function() expired,
      _FolderState state,
    )
    operation,
  );

  Future<Uint8List> _read(_FolderGrant grant, String id, int maxBytes) async {
    if (maxBytes < 0) {
      throw const _FolderFailure(BackupStorageTooLargeFailure());
    }
    final bytes = await FolderBackupStorage._channel.invokeMethod<Uint8List>(
      'read',
      {
        'token': grant.token,
        'accountId': grant.accountId,
        'id': id,
        'maxBytes': maxBytes,
      },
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

final class _FolderSession extends _FolderView implements StorageSession {
  static const _extension = '.bip138';

  final String _scope;
  final _Slot _slot;

  _FolderSession(
    super._storage,
    this._scope,
    this._slot,
    super._selection,
    super.name,
  );

  @override
  Future<Result<List<StoredObject>, BackupStorageFailure>> list({
    required String mimeType,
    String? namePrefix,
  }) => _run((grant, expired, _) async {
    final entries = await FolderBackupStorage._channel
        .invokeListMethod<Object?>('list', {
          'token': grant.token,
          'accountId': grant.accountId,
        });
    if (entries == null) throw const FormatException();
    final result = <StoredObject>[];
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
        try {
          final bytes = await _read(
            grant,
            entry['id'] as String,
            _FolderView._maxBackupBytes,
          );
          if (sha256.convert(bytes).toString() == receipt) {
            durability = Durability.durable;
          }
        } on PlatformException catch (error) {
          if (error.code == 'notFound') continue;
          if (error.code != 'tooLarge') rethrow;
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
    return _run((grant, expired, state) async {
      if (expected == null) {
        throw const _FolderFailure(BackupStorageTooLargeFailure());
      }
      final entry = await _invokeMap('create', grant.token, {
        'accountId': grant.accountId,
        'name': name,
        'mimeType': mimeType,
        'bytes': expected,
      });
      if (expired()) throw TimeoutException('Folder write expired');
      final id = entry['id'] as String;
      final actual = await _read(grant, id, expected.length);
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
      _run((grant, _, state) async {
        final id = _nativeId(object);
        await FolderBackupStorage._channel.invokeMethod<void>('delete', {
          'token': grant.token,
          'accountId': grant.accountId,
          'id': id,
        });
        if (grant.receipts.remove(id) != null) {
          await _storage._store.write(state.encode());
        }
      });

  @override
  Future<Result<void, BackupStorageFailure>> disconnect() =>
      _run((grant, _, state) async {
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
    Future<T> Function(
      _FolderGrant grant,
      bool Function() expired,
      _FolderState state,
    )
    operation,
  ) => _storage._run(FolderBackupStorage._ioDeadline, (expired) async {
    if (_disposed) throw _authorizationRequired;
    final state = await _storage._readState();
    final current = state.scopes[_scope]?.slot(_slot);
    if (current == null || current.revision != _selection.revision) {
      throw _revoked;
    }
    if (_disposed) throw _authorizationRequired;
    if (expired()) throw TimeoutException('Folder operation expired');
    return operation(current, expired, state);
  });
}

/// Reads a folder the user picked for restore discovery. The pick is never
/// written to the grant store, so the configured destination and its receipts
/// stay exactly as they were.
final class _FolderDiscoverySession extends _FolderView {
  static const _extension = '.bip138';

  bool _closed = false;

  _FolderDiscoverySession(super._storage, super._selection, super.name);

  @override
  Future<Result<List<StoredObject>, BackupStorageFailure>> list({
    required String mimeType,
    String? namePrefix,
  }) => _run((grant, expired, _) async {
    final entries = await FolderBackupStorage._channel
        .invokeListMethod<Object?>('list', {
          'token': grant.token,
          'accountId': grant.accountId,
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
    await _storage._run(FolderBackupStorage._ioDeadline, (_) async {
      await _storage._releaseIfUnreferenced(
        await _storage._readState(),
        _selection.token,
      );
    });
  }

  @override
  Future<Result<T, BackupStorageFailure>> _run<T>(
    Future<T> Function(
      _FolderGrant grant,
      bool Function() expired,
      _FolderState state,
    )
    operation,
  ) => _storage._run(FolderBackupStorage._ioDeadline, (expired) async {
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
        entry.configured?.token == token || entry.pending?.token == token,
  );

  String encode() => jsonEncode({
    'scopes': {
      for (final MapEntry(:key, :value) in scopes.entries)
        if (!value.isEmpty) key: value.toJson(),
    },
  });
}

final class _ScopeGrants {
  _FolderGrant? configured;
  _FolderGrant? pending;

  _ScopeGrants();

  factory _ScopeGrants.decode(Map<String, dynamic> data) => _ScopeGrants()
    ..configured = switch (data['configured']) {
      final Map<String, dynamic> grant => _FolderGrant.decode(grant),
      _ => null,
    }
    ..pending = switch (data['pending']) {
      final Map<String, dynamic> grant => _FolderGrant.decode(grant),
      _ => null,
    };

  bool get isEmpty => configured == null && pending == null;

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
  };
}

final class _FolderGrant {
  final String token;
  final String accountId;
  final String revision;
  final Map<String, String> receipts;

  _FolderGrant(this.token, this.accountId, this.revision, this.receipts);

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

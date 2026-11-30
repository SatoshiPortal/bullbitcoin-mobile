import 'dart:typed_data';

import 'package:backup_storage/backup_storage.dart';
import 'package:primitives/primitives.dart';

final class MemoryBackupStorage implements BackupStorage {
  final Map<String, Map<StoredObject, Uint8List>> accounts = {};
  final List<String> deleted = [];
  final Set<String> unavailableReads = {};
  final Durability durability;

  String _accountId = 'a';
  final Map<String, String> _scoped = {};
  final Map<String, String> _pending = {};

  /// Account the configured grant currently resolves to, for every scope that
  /// has not committed a choice of its own. Assigning it simulates a change
  /// of the account behind all of them.
  String get accountId => _accountId;
  set accountId(String value) {
    _accountId = value;
    _scoped.clear();
  }

  /// Account the user would pick in a discovery dialog or an interactive
  /// authorization. An interactive authorization keeps it pending until
  /// [commitAuthorization]; a discovery view reads it and changes nothing.
  String discoveryAccountId = 'a';
  int created = 0;
  int interactiveAuthorizations = 0;
  int commits = 0;
  int discards = 0;
  final List<String> scopes = [];
  int discoveries = 0;
  bool failAfterCreate = false;
  bool corruptRead = false;

  /// Runs at the start of every read / listing: a test ends a session here.
  Future<void> Function()? onRead;
  Future<void> Function()? onList;
  Future<void> Function()? onAuthorize;

  @override
  final BackupDestination destination;

  MemoryBackupStorage({
    this.destination = BackupDestination.googleDrive,
    this.durability = Durability.durable,
  });

  Map<StoredObject, Uint8List> get objects =>
      accounts.putIfAbsent(accountId, () => {});

  String accountOf(String scope) => _scoped[scope] ?? _accountId;

  bool hasPending(String scope) => _pending.containsKey(scope);

  @override
  Future<Result<StorageSession, BackupStorageFailure>> authorize({
    required bool interactive,
    String scope = '',
  }) async {
    scopes.add(scope);
    await onAuthorize?.call();
    if (interactive) {
      interactiveAuthorizations++;
      _pending[scope] = discoveryAccountId;
      return Ok(
        _Session(
          this,
          discoveryAccountId,
          accounts.putIfAbsent(discoveryAccountId, () => {}),
        ),
      );
    }
    final account = accountOf(scope);
    return Ok(_Session(this, account, accounts.putIfAbsent(account, () => {})));
  }

  @override
  Future<Result<void, BackupStorageFailure>> commitAuthorization({
    String scope = '',
  }) async {
    final pending = _pending.remove(scope);
    if (pending == null) return const Ok(null);
    commits++;
    _scoped[scope] = pending;
    _accountId = pending;
    return const Ok(null);
  }

  @override
  Future<Result<void, BackupStorageFailure>> discardAuthorization({
    String scope = '',
  }) async {
    if (_pending.remove(scope) != null) discards++;
    return const Ok(null);
  }

  @override
  Future<Result<StorageReadSession, BackupStorageFailure>>
  authorizeForDiscovery() async {
    discoveries++;
    return Ok(
      _Session(
        this,
        discoveryAccountId,
        accounts.putIfAbsent(discoveryAccountId, () => {}),
      ),
    );
  }
}

final class _Session implements StorageSession {
  final MemoryBackupStorage storage;
  final Map<StoredObject, Uint8List> objects;

  @override
  final StorageAccount account;

  _Session(this.storage, String accountId, this.objects)
    : account = StorageAccount(id: accountId);

  @override
  Future<Result<StoredObject, BackupStorageFailure>> create({
    required String name,
    required String mimeType,
    required Uint8List bytes,
  }) async {
    final object = StoredObject(
      id: '${++storage.created}',
      name: name,
      size: bytes.length,
      createdAt: DateTime.utc(2026).add(Duration(seconds: storage.created)),
      durability: storage.durability,
    );
    objects[object] = Uint8List.fromList(bytes);
    if (storage.failAfterCreate) {
      return const Err(BackupStorageUnavailableFailure());
    }
    return Ok(object);
  }

  @override
  Future<Result<List<StoredObject>, BackupStorageFailure>> list({
    required String mimeType,
    String? namePrefix,
  }) async {
    await storage.onList?.call();
    return Ok(objects.keys.toList());
  }

  @override
  Future<Result<Uint8List, BackupStorageFailure>> read(
    StoredObject object, {
    required int maxBytes,
  }) async {
    await storage.onRead?.call();
    if (storage.unavailableReads.contains(object.id)) {
      return const Err(BackupStorageUnavailableFailure());
    }
    final bytes = objects[object];
    if (bytes == null) return const Err(BackupStorageNotFoundFailure());
    if (bytes.length > maxBytes) {
      return const Err(BackupStorageTooLargeFailure());
    }
    return Ok(storage.corruptRead ? Uint8List(1) : Uint8List.fromList(bytes));
  }

  @override
  Future<Result<void, BackupStorageFailure>> delete(StoredObject object) async {
    storage.deleted.add(object.id);
    objects.remove(object);
    return const Ok(null);
  }

  @override
  Future<Result<void, BackupStorageFailure>> disconnect() async =>
      const Ok(null);

  @override
  Future<void> close() async {
    dispose();
  }

  @override
  void dispose() {}
}

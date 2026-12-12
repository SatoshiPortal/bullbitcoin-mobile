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
  final Map<String, ({String account, String pick})> _pending = {};
  final Map<String, String?> _promoted = {};
  int _picks = 0;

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

  /// Runs once an interactive pick is recorded as pending, before the
  /// authorization returns: the moment another engine could read the store.
  Future<void> Function()? onPicked;
  int created = 0;
  int interactiveAuthorizations = 0;
  int commits = 0;
  int discards = 0;
  int reconciles = 0;
  int rollbacks = 0;
  int dropped = 0;
  final List<String> scopes = [];
  int discoveries = 0;
  bool failAfterCreate = false;

  /// Fails every create before the object exists, as a network drop does.
  bool failCreate = false;

  /// Fails deletion without removing the object.
  bool failDelete = false;

  /// Fails every interactive authorization, as a dismissed picker does.
  BackupStorageFailure? failInteractive;

  /// What the storage calls the account, when it has a name.
  String? displayName;
  bool corruptRead = false;

  /// Runs at the start of every read / listing: a test ends a session here.
  Future<void> Function()? onRead;
  Future<void> Function()? onList;
  BackupStorageFailure? failBoundedList;
  Future<void> Function()? onAuthorize;
  Future<void> Function()? onCommit;
  Future<void> Function()? onDiscover;
  BackupStorageFailure? Function(String? selectedAccount)? failReconcile;

  /// Fails every noninteractive authorization, as a storage that is down.
  BackupStorageFailure? failAuthorize;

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
    final failing = failAuthorize;
    if (!interactive && failing != null) return Err(failing);
    final dismissed = failInteractive;
    if (interactive && dismissed != null) return Err(dismissed);
    if (interactive) {
      interactiveAuthorizations++;
      final pick = 'pick${++_picks}';
      _pending[scope] = (account: discoveryAccountId, pick: pick);
      await onPicked?.call();
      return Ok(
        _Session(
          this,
          discoveryAccountId,
          accounts.putIfAbsent(discoveryAccountId, () => {}),
          pick: pick,
          name: displayName,
        ),
      );
    }
    final account = accountOf(scope);
    return Ok(
      _Session(
        this,
        account,
        accounts.putIfAbsent(account, () => {}),
        name: displayName,
        scope: scope,
      ),
    );
  }

  /// The pick still pending for [scope], if any.
  String? pendingPick(String scope) => _pending[scope]?.pick;

  /// The pick a test plants for [scope], as an interruption would leave it.
  void leavePending(String scope, String account) =>
      _pending[scope] = (account: account, pick: 'pick${++_picks}');

  @override
  Future<Result<void, BackupStorageFailure>> commitAuthorization({
    String scope = '',
    required String pick,
  }) async {
    final pending = _pending[scope];
    if (pending == null || pending.pick != pick) {
      return const Err(BackupStoragePermissionRevokedFailure());
    }
    await onCommit?.call();
    _pending.remove(scope);
    commits++;
    // The old grant is kept until the caller's record is settled.
    _promoted[scope] = _scoped[scope] ?? _accountId;
    _scoped[scope] = pending.account;
    _accountId = pending.account;
    return const Ok(null);
  }

  @override
  Future<Result<bool, BackupStorageFailure>> isAuthorizationPending({
    String scope = '',
    required String pick,
  }) async => Ok(_pending[scope]?.pick == pick);

  @override
  Future<Result<void, BackupStorageFailure>> discardAuthorization({
    String scope = '',
    required String pick,
  }) async {
    final pending = _pending[scope];
    if (pending == null || pending.pick != pick) {
      return const Ok(null);
    }
    _pending.remove(scope);
    discards++;
    return const Ok(null);
  }

  @override
  Future<Result<void, BackupStorageFailure>> reconcileAuthorization({
    String scope = '',
    String? selectedAccount,
    Set<String> keepPicks = const {},
  }) async {
    reconciles++;
    final failure = failReconcile?.call(selectedAccount);
    if (failure != null) return Err(failure);
    final pending = _pending[scope];
    if (pending != null && !keepPicks.contains(pending.pick)) {
      _pending.remove(scope);
      dropped++;
    }
    if (_promoted.containsKey(scope)) {
      final previous = _promoted.remove(scope);
      if (previous != null && selectedAccount != _scoped[scope]) {
        rollbacks++;
        _scoped[scope] = previous;
        _accountId = previous;
      }
    }
    return const Ok(null);
  }

  @override
  Future<Result<StorageReadSession, BackupStorageFailure>>
  authorizeForDiscovery() async {
    discoveries++;
    await onDiscover?.call();
    return Ok(
      _Session(
        this,
        discoveryAccountId,
        accounts.putIfAbsent(discoveryAccountId, () => {}),
        name: displayName,
      ),
    );
  }
}

final class _Session implements AccountBoundStorageSession {
  final MemoryBackupStorage storage;
  final Map<StoredObject, Uint8List> objects;
  final String scope;

  @override
  final StorageAccount account;

  _Session(
    this.storage,
    String accountId,
    this.objects, {
    String? pick,
    String? name,
    this.scope = '',
  }) : account = StorageAccount(
         id: accountId,
         displayName: name,
         pendingPick: pick,
       );

  @override
  bool get isAccountCurrent => storage.accountOf(scope) == account.id;

  @override
  Future<Result<StoredObject, BackupStorageFailure>> create({
    required String name,
    required String mimeType,
    required Uint8List bytes,
  }) async {
    if (storage.failCreate) {
      return const Err(BackupStorageUnavailableFailure());
    }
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
  Future<Result<StorageListing, BackupStorageFailure>> listBounded({
    required String mimeType,
    required int maxObjects,
    String? namePrefix,
  }) async {
    await storage.onList?.call();
    final failure = storage.failBoundedList;
    if (failure != null) return Err(failure);
    return Ok((
      objects: objects.keys.take(maxObjects).toList(),
      truncated: objects.length > maxObjects,
    ));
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
    if (storage.failDelete) {
      return const Err(BackupStorageUnavailableFailure());
    }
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

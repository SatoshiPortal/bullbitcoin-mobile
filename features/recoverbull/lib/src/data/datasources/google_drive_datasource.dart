import 'dart:convert';

import 'package:backup_storage/backup_storage.dart';
import 'package:primitives/primitives.dart';

import '../mappers/encrypted_vault_mapper.dart';
import '../models/drive_file_metadata_model.dart';

class GoogleDriveAppDatasource {
  static const _mimeType = 'application/json';
  static const _maxVaultBytes = 2 * 1024 * 1024;

  final BackupStorage _storage;
  StorageSession? _session;
  int _requestGeneration = 0;
  bool _disposed = false;

  GoogleDriveAppDatasource({BackupStorage? storage})
    : _storage = storage ?? GoogleDriveBackupStorage();

  Future<StorageAccount> connect() async =>
      await _connect(interactive: true) ??
      (throw const _DriveOperationException());

  String? get currentAccount => switch (_session) {
    AccountBoundStorageSession(isAccountCurrent: true, :final account) =>
      account.id,
    _ => null,
  };

  Future<String?> connectSilently() async =>
      (await _connect(interactive: false))?.id;

  Future<StorageAccount?> _connect({required bool interactive}) async {
    _checkNotDisposed();
    final generation = ++_requestGeneration;
    final result = await _storage.authorize(interactive: interactive);
    if (generation != _requestGeneration) {
      if (result case Ok(:final value)) value.dispose();
      if (interactive) throw const _DriveOperationException();
      return null;
    }

    switch (result) {
      case Ok(:final value):
        _replaceSession(value);
        return value.account;
      case Err():
        _replaceSession(null);
        if (!interactive) return null;
        throw const _DriveOperationException();
    }
  }

  Future<void> disconnect() async {
    _checkNotDisposed();
    final generation = ++_requestGeneration;
    final result = await _storage.authorize(interactive: false);
    if (generation != _requestGeneration) {
      if (result case Ok(:final value)) value.dispose();
      throw const _DriveOperationException();
    }
    _replaceSession(null);

    switch (result) {
      case Ok(:final value):
        try {
          _value(await value.disconnect());
        } finally {
          value.dispose();
        }
      case Err(failure: BackupStorageAuthorizationRequiredFailure()):
        return;
      case Err():
        throw const _DriveOperationException();
    }
  }

  /// Releases the session without revoking the user's Drive grant.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _requestGeneration++;
    _replaceSession(null);
  }

  Future<List<DriveFileMetadataModel>> fetchAllMetadata() async {
    final objects = _value(await _connectedSession.list(mimeType: _mimeType));
    return objects.map(DriveFileMetadataModel.fromStoredObject).toList();
  }

  Future<List<int>> fetchFileContent(String fileId) async =>
      (await readVaultFile(fileId)).bytes;

  Future<({List<int> bytes, StorageAccount account})> readVaultFile(
    String fileId,
  ) async {
    final session = _connectedSession;
    final result = await session.read(
      _objectReference(fileId),
      maxBytes: _maxVaultBytes,
    );
    if (result case Err(failure: BackupStorageTooLargeFailure())) {
      throw const FormatException('Drive vault exceeds size limit');
    }
    return (bytes: _value(result), account: session.account);
  }

  Future<void> trash(String fileId) async {
    _value(await _connectedSession.delete(_objectReference(fileId)));
  }

  Future<StorageAccount> store(
    String content, {
    StorageAccount? expectedAccount,
  }) async {
    final session = _connectedSession;
    if (expectedAccount != null && session.account.id != expectedAccount.id) {
      throw const _DriveOperationException();
    }
    final vault = EncryptedVaultMapper.parse(content);
    final jsonVault = EncryptedVaultMapper.fromEntity(vault).toFile();
    final stored = _value(
      await session.create(
        name: vault.filename,
        mimeType: _mimeType,
        bytes: utf8.encode(jsonVault),
      ),
    );
    if (stored.durability != Durability.durable) {
      throw const _DriveOperationException();
    }
    return session.account;
  }

  StorageSession get _connectedSession {
    _checkNotDisposed();
    final session = _session;
    if (session == null) throw const _DriveOperationException();
    return session;
  }

  void _checkNotDisposed() {
    if (_disposed) throw StateError('Drive datasource is disposed');
  }

  void _replaceSession(StorageSession? session) {
    final previous = _session;
    _session = session;
    if (!identical(previous, session)) previous?.dispose();
  }

  // Drive reads and deletes use only the opaque ID, including after a refresh.
  StoredObject _objectReference(String id) =>
      StoredObject(id: id, name: '', durability: Durability.durable);

  T _value<T>(Result<T, BackupStorageFailure> result) => switch (result) {
    Ok(:final value) => value,
    Err() => throw const _DriveOperationException(),
  };
}

final class _DriveOperationException implements Exception {
  const _DriveOperationException();
}

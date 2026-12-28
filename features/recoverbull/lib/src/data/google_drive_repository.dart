import 'dart:convert';

import 'package:backup_storage/backup_storage.dart' show StorageAccount;
import 'package:bull_logger/bull_logger.dart';
import 'package:primitives/primitives.dart';

import '../domain/entities/drive_file_metadata.dart';
import '../domain/entities/drive_vault_read_receipt.dart';
import '../domain/entities/encrypted_vault.dart';
import '../domain/recoverbull_failure.dart';
import '../domain/repositories/google_drive_repository.dart';
import 'datasources/google_drive_datasource.dart';
import 'mappers/encrypted_vault_mapper.dart';

/// Data boundary for Google Drive vault storage. Catches Drive/auth/IO
/// exceptions, logs safe classifications, and returns a [RecoverBullFailure].
final class GoogleDriveRepositoryImpl implements GoogleDriveRepository {
  final GoogleDriveAppDatasource _dataSource;
  Future<void> _queue = Future<void>.value();
  String? _account;
  int _accountGeneration = 0;
  bool _disposed = false;
  final _selections = Expando<({String account, int generation})>();

  GoogleDriveRepositoryImpl({required GoogleDriveAppDatasource datasource})
    : _dataSource = datasource;

  @override
  Future<Result<StorageAccount, RecoverBullFailure>> connect() async {
    return _serialized(() async {
      try {
        return Ok(await _connectInteractively());
      } on Exception {
        log.warning('recoverbull.drive.operation.failed');
        return const Err(RecoverBullUnexpectedFailure());
      }
    });
  }

  @override
  Future<void> disconnect() => _serialized(() async {
    _accountGeneration++;
    _account = null;
    await _dataSource.disconnect();
  });

  @override
  Future<Result<List<DriveFileMetadata>, RecoverBullFailure>> fetchAllMetadata({
    required bool interactive,
  }) async {
    return _serialized(() async {
      try {
        final account = interactive
            ? (await _connectInteractively()).id
            : await _currentOrSilentAccount();
        if (account == null) return const Err(VaultStorageFailure());
        final generation = _accountGeneration;
        final files = await _dataSource.fetchAllMetadata();
        if (_disposed) return const Err(VaultCancelledFailure());
        return Ok(
          files.map((file) {
            final entity = file.toEntity();
            _selections[entity] = (account: account, generation: generation);
            return entity;
          }).toList(),
        );
      } on Exception {
        log.warning('recoverbull.drive.operation.failed');
        return const Err(RecoverBullUnexpectedFailure());
      }
    });
  }

  @override
  Future<Result<DriveVaultReadReceipt, RecoverBullFailure>> fetchVault(
    DriveFileMetadata file,
  ) async {
    return _serialized(() async {
      try {
        await _checkSelection(file);
        final read = await _dataSource.readVaultFile(file.id);
        return Ok((
          vault: EncryptedVaultMapper.parse(utf8.decode(read.bytes)),
          account: read.account,
        ));
      } on Exception {
        log.warning('recoverbull.drive.operation.failed');
        return const Err(RecoverBullUnexpectedFailure());
      }
    });
  }

  /// Raw file content (not parsed as a vault) — used when exporting a backup
  /// file verbatim to local storage.
  @override
  Future<Result<String, RecoverBullFailure>> fetchRawFile(
    DriveFileMetadata file,
  ) async {
    return _serialized(() async {
      try {
        await _checkSelection(file);
        return Ok(await _fetchContent(file.id));
      } on Exception {
        log.warning('recoverbull.drive.operation.failed');
        return const Err(RecoverBullUnexpectedFailure());
      }
    });
  }

  @override
  Future<Result<StorageAccount, RecoverBullFailure>> store(
    EncryptedVault vault, {
    StorageAccount? expectedAccount,
  }) async {
    final content = EncryptedVaultMapper.fromEntity(vault).toFile();
    return _serialized(() async {
      try {
        return Ok(
          await _dataSource.store(content, expectedAccount: expectedAccount),
        );
      } on Exception {
        log.warning('recoverbull.drive.operation.failed');
        return const Err(RecoverBullUnexpectedFailure());
      }
    });
  }

  @override
  Future<Result<Null, RecoverBullFailure>> trash(DriveFileMetadata file) async {
    return _serialized(() async {
      try {
        await _checkSelection(file);
        await _dataSource.trash(file.id);
        return const Ok(null);
      } on Exception {
        log.warning('recoverbull.drive.operation.failed');
        return const Err(RecoverBullUnexpectedFailure());
      }
    });
  }

  Future<StorageAccount> _connectInteractively() async {
    _accountGeneration++;
    _account = null;
    final account = await _dataSource.connect();
    _account = account.id;
    return account;
  }

  Future<String?> _currentOrSilentAccount() async {
    final account =
        _dataSource.currentAccount ?? await _dataSource.connectSilently();
    if (account != _account) _accountGeneration++;
    _account = account;
    return account;
  }

  Future<void> _checkSelection(DriveFileMetadata file) async {
    final selection = _selections[file];
    if (selection == null ||
        selection.generation != _accountGeneration ||
        await _currentOrSilentAccount() != selection.account ||
        selection.generation != _accountGeneration) {
      throw const _DriveSessionExpiredException();
    }
  }

  Future<String> _fetchContent(String fileId) async {
    final bytes = await _dataSource.fetchFileContent(fileId);
    return utf8.decode(bytes);
  }

  /// Cancels queued operations and releases the storage session.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _accountGeneration++;
    _dataSource.dispose();
  }

  Future<T> _serialized<T>(Future<T> Function() action) {
    if (_disposed) throw StateError('Drive repository is disposed');
    final start = _queue;
    Future<T> run() {
      if (_disposed) throw const _DriveSessionExpiredException();
      return action();
    }

    final result = start.then((_) => run(), onError: (_, _) => run());
    _queue = result.then<void>((_) {}, onError: (_, _) {});
    return result;
  }
}

final class _DriveSessionExpiredException implements Exception {
  const _DriveSessionExpiredException();
}

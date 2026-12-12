import 'mappers/encrypted_vault_mapper.dart';

import 'dart:convert';

import 'datasources/google_drive_datasource.dart';
import '../domain/entities/drive_file_metadata.dart';
import '../domain/entities/drive_vault_read_receipt.dart';
import '../domain/entities/encrypted_vault.dart';
import '../domain/recoverbull_failure.dart';
import '../domain/repositories/google_drive_repository.dart';

import 'package:backup_storage/backup_storage.dart' show StorageAccount;
import 'package:bull_logger/bull_logger.dart';
import 'package:primitives/primitives.dart';

/// Data boundary for Google Drive vault storage. Catches Drive/auth/IO
/// exceptions, logs safe classifications, and returns a [RecoverBullFailure].
final class GoogleDriveRepositoryImpl implements GoogleDriveRepository {
  final GoogleDriveAppDatasource _dataSource;
  Future<void> _queue = Future<void>.value();
  int _accountGeneration = 0;
  bool _disposed = false;
  final _selections = Expando<({String account, int generation})>();

  GoogleDriveRepositoryImpl({required GoogleDriveAppDatasource datasource})
    : _dataSource = datasource;

  @override
  Future<Result<StorageAccount, RecoverBullFailure>> connect() async {
    return _serialized(() async {
      _accountGeneration++;
      try {
        return Ok(await _dataSource.connect());
      } on Exception {
        log.warning('recoverbull.drive.operation.failed');
        return const Err(RecoverBullUnexpectedFailure());
      }
    });
  }

  @override
  Future<String?> connectSilently() => _serialized(_dataSource.connectSilently);

  @override
  Future<void> disconnect() => _serialized(() async {
    _accountGeneration++;
    await _dataSource.disconnect();
  });

  @override
  Future<T> withDiscoverySession<T>(
    Future<T> Function(GoogleDriveDiscoverySession? session) action,
  ) async {
    final session = await _serialized(() async {
      final account = await _dataSource.connectSilently();
      return account == null
          ? null
          : _Session(this, account, _accountGeneration);
    });
    try {
      return await action(session);
    } finally {
      session?._active = false;
    }
  }

  @override
  Future<Result<List<DriveFileMetadata>, RecoverBullFailure>>
  fetchAllMetadata() async {
    return _serialized(() async {
      try {
        return Ok(await _fetchAllMetadata());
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

  /// Fetches the most recently created vault. (The "pick latest" shaping lives
  /// here, not in the use-case, and an empty Drive surfaces as a failure rather
  /// than the `StateError` `reduce` would throw.)
  @override
  Future<Result<EncryptedVault, RecoverBullFailure>> fetchLatestVault() async {
    return _serialized(() async {
      try {
        final backups = await _fetchAllMetadata();
        if (backups.isEmpty) {
          return const Err(RecoverBullUnexpectedFailure());
        }
        final latest = backups.reduce(
          (a, b) => a.createdTime.compareTo(b.createdTime) > 0 ? a : b,
        );
        await _checkSelection(latest);
        return Ok(EncryptedVaultMapper.parse(await _fetchContent(latest.id)));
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

  Future<List<DriveFileMetadata>> _fetchAllMetadata() async {
    final account = await _dataSource.connectSilently();
    if (account == null) throw const _DiscoverySessionExpiredException();
    final generation = _accountGeneration;
    final files = await _dataSource.fetchAllMetadata();
    return files.map((file) {
      final entity = file.toEntity();
      _selections[entity] = (account: account, generation: generation);
      return entity;
    }).toList();
  }

  Future<void> _checkSelection(DriveFileMetadata file) async {
    final selection = _selections[file];
    if (selection == null ||
        selection.generation != _accountGeneration ||
        await _dataSource.connectSilently() != selection.account) {
      throw const _DiscoverySessionExpiredException();
    }
  }

  Future<String> _fetchContent(String fileId) async {
    final bytes = await _dataSource.fetchFileContent(fileId);
    return utf8.decode(bytes);
  }

  /// Cancels queued discovery capabilities and releases the storage session.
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
      if (_disposed) throw const _DiscoverySessionExpiredException();
      return action();
    }

    final result = start.then((_) => run(), onError: (_, _) => run());
    _queue = result.then<void>((_) {}, onError: (_, _) {});
    return result;
  }

  Future<T> _withCurrentAccount<T>(
    _Session session,
    Future<T> Function() action,
  ) => _serialized(() async {
    _checkDiscoverySession(session);
    final account = await _dataSource.connectSilently();
    _checkDiscoverySession(session);
    if (account != session.account) {
      throw const _DiscoverySessionExpiredException();
    }
    return action();
  });

  void _checkDiscoverySession(_Session session) {
    if (_disposed ||
        !session._active ||
        session._generation != _accountGeneration) {
      throw const _DiscoverySessionExpiredException();
    }
  }

  Future<List<DriveFileMetadata>> _sessionMetadata(_Session session) =>
      _withCurrentAccount(session, () async {
        final files = await _dataSource.fetchAllMetadata();
        _checkDiscoverySession(session);
        return files.map((file) => file.toEntity()).toList();
      });
}

final class _Session implements GoogleDriveDiscoverySession {
  final GoogleDriveRepositoryImpl _repository;
  @override
  final String account;
  final int _generation;
  bool _active = true;

  _Session(this._repository, this.account, this._generation);

  @override
  Future<T> withCurrentAccount<T>(Future<T> Function() action) =>
      _repository._withCurrentAccount(this, action);

  @override
  Future<List<DriveFileMetadata>> fetchAllMetadata() =>
      _repository._sessionMetadata(this);

  @override
  Future<String> fetchRawFile(String fileId) =>
      withCurrentAccount(() => _repository._fetchContent(fileId));
}

final class _DiscoverySessionExpiredException implements Exception {
  const _DiscoverySessionExpiredException();
}

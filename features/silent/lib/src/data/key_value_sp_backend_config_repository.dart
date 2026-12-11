import 'dart:async';
import 'dart:convert';

import 'package:bull_logger/bull_logger.dart';

import 'package:secrets/secrets.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/data/mappers/sp_backend_config_mapper.dart';
import 'package:silent/src/data/sp_backend_config_model.dart';
import 'package:silent/src/domain/repositories/sp_backend_config_repository.dart';
import 'package:silent/src/domain/entities/sp_backend_config.dart';
import 'package:silent/src/domain/silent_failure.dart';

class KeyValueSpBackendConfigRepository implements SpBackendConfigRepository {
  final SilentPaymentKeychain _storage;
  final _networkObservations = StreamController<void>.broadcast(sync: true);
  Result<BitcoinNetwork?, SilentFailure>? _observedNetwork;
  int _revision = 0;
  int _writeGeneration = 0;
  int _writes = 0;
  int _reads = 0;

  // Cached view of "is set up" for the GoRouter redirect, which cannot await.
  bool _isSetUp = false;

  KeyValueSpBackendConfigRepository({required this._storage});

  @override
  Result<BitcoinNetwork?, SilentFailure>? get observedNetwork =>
      _reads == 0 && _writes == 0 ? _observedNetwork : null;

  @override
  Stream<void> get networkObservations => _networkObservations.stream;

  Future<void> close() => _networkObservations.close();

  void _resolved() {
    if (_reads != 0 || _writes != 0) return;
    _notify();
  }

  void _notify() {
    if (!_networkObservations.isClosed) _networkObservations.add(null);
  }

  @override
  bool get isSetUpNow => _isSetUp;

  @override
  void setIsSetUpNow({required bool isSetUp}) => _isSetUp = isSetUp;

  @override
  Future<Result<void, SilentFailure>> save(SpBackendConfig config) async {
    return _mutate(() => _save(config), config.network);
  }

  Future<Result<void, SilentFailure>> _save(SpBackendConfig config) async {
    try {
      final result = await _storage.writeBackend(
        jsonEncode(SpBackendConfigMapper.toModel(config).toJson()),
      );
      if (result case Err(:final failure)) {
        return Err(
          SilentUnexpected(
            'SP backend config save failed: ${failure.logMessage}',
          ),
        );
      }
      return const Ok(null);
    } catch (e) {
      return Err(SilentUnexpected('SP backend config save failed: $e'));
    }
  }

  @override
  Future<Result<SpBackendConfig?, SilentFailure>> fetch() async {
    final revision = ++_revision;
    _reads++;
    _notify();
    try {
      final result = await _fetch();
      if (revision == _revision && _writes == 0) {
        _observedNetwork = switch (result) {
          Ok(:final value) => Ok(value?.network),
          Err() => const Err(SilentUnexpected('SP configuration unavailable')),
        };
      }
      return result;
    } finally {
      --_reads;
      _resolved();
    }
  }

  Future<Result<SpBackendConfig?, SilentFailure>> _fetch() async {
    final String? jsonString;
    try {
      switch (await _storage.readBackend()) {
        case Ok(:final value):
          jsonString = value;
        case Err(:final failure):
          return Err(
            SilentUnexpected(
              'SP backend config read failed: ${failure.logMessage}',
            ),
          );
      }
    } catch (e) {
      // A locked keystore must not throw past the repository boundary.
      return Err(SilentUnexpected('SP backend config read failed: $e'));
    }
    if (jsonString == null) {
      return const Ok(null);
    }
    // Corrupt JSON (FormatException) or an unknown network name (ArgumentError
    // from SpNetwork.values.byName) become a typed failure, kept apart from a
    // read failure so a locked keystore is not reported as a bad config.
    try {
      final json = jsonDecode(jsonString) as Map<String, dynamic>;
      return Ok(
        SpBackendConfigMapper.toEntity(SpBackendConfigModel.fromJson(json)),
      );
    } catch (_) {
      log.warning('SP backend config parse failed');
      return const Err(SilentConfigInvalid('SP backend config parse failed'));
    }
  }

  @override
  Future<Result<void, SilentFailure>> delete() => _mutate(_delete, null);

  Future<Result<void, SilentFailure>> _mutate(
    Future<Result<void, SilentFailure>> Function() write,
    BitcoinNetwork? network,
  ) async {
    ++_revision;
    final generation = ++_writeGeneration;
    final overlaps = _writes++ != 0;
    _observedNetwork = null;
    _notify();
    try {
      final result = await write();
      if (!overlaps && generation == _writeGeneration) {
        _observedNetwork = switch (result) {
          Ok() => Ok(network),
          Err() => const Err(SilentUnexpected('SP configuration unavailable')),
        };
      }
      return result;
    } finally {
      --_writes;
      ++_revision;
      _resolved();
    }
  }

  Future<Result<void, SilentFailure>> _delete() async {
    try {
      final result = await _storage.deleteBackend();
      if (result case Err(:final failure)) {
        return Err(
          SilentUnexpected(
            'SP backend config delete failed: ${failure.logMessage}',
          ),
        );
      }
      return const Ok(null);
    } catch (e) {
      return Err(SilentUnexpected('SP backend config delete failed: $e'));
    }
  }
}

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
  static const _birthdayKey = 'birthdayHeight';

  final SilentPaymentKeychain _storage;

  // The config and the birthday share one stored record, so its writes run
  // one at a time: neither can be lost to the other.
  Future<void> _lastWrite = Future.value();

  // Cached view of "is set up" for the GoRouter redirect, which cannot await.
  bool _isSetUp = false;

  KeyValueSpBackendConfigRepository({required this._storage});

  @override
  bool get isSetUpNow => _isSetUp;

  @override
  void setIsSetUpNow({required bool isSetUp}) => _isSetUp = isSetUp;

  @override
  Future<Result<void, SilentFailure>> save(SpBackendConfig config) =>
      _inTurn(() async {
        try {
          // The birthday belongs to the wallet, not to one config: a changed
          // config keeps it.
          final int? birthday;
          switch (await _record('SP backend config save')) {
            case Err(:final failure):
              return Err(failure);
            case Ok(:final value):
              birthday = _birthdayOf(value);
          }
          final result = await _storage.writeBackend(
            jsonEncode({
              ...SpBackendConfigMapper.toModel(config).toJson(),
              _birthdayKey: ?birthday,
            }),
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
          return Err(
            SilentUnexpected('SP backend config save failed: ${e.runtimeType}'),
          );
        }
      });

  @override
  Future<Result<SpBackendConfig?, SilentFailure>> fetch() async {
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
      return Err(
        SilentUnexpected('SP backend config read failed: ${e.runtimeType}'),
      );
    }
    if (jsonString == null || jsonString.isEmpty) {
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
    } catch (e) {
      // Logged here because the callers that fold this to "no config" cannot.
      log.warning('SP backend config parse failed: ${e.runtimeType}');
      return Err(
        SilentConfigInvalid('SP backend config parse failed: ${e.runtimeType}'),
      );
    }
  }

  @override
  Future<Result<void, SilentFailure>> delete() => _inTurn(() async {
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
      return Err(
        SilentUnexpected('SP backend config delete failed: ${e.runtimeType}'),
      );
    }
  });

  @override
  Future<Result<int?, SilentFailure>> birthdayHeight() async {
    try {
      return (await _record('SP birthday read')).map(_birthdayOf);
    } catch (e) {
      return Err(SilentUnexpected('SP birthday read failed: ${e.runtimeType}'));
    }
  }

  @override
  Future<Result<void, SilentFailure>> recordBirthdayHeight(
    int height,
  ) => _inTurn(() async {
    try {
      final Map<String, dynamic>? record;
      switch (await _record('SP birthday save')) {
        case Err(:final failure):
          return Err(failure);
        case Ok(:final value):
          record = value;
      }
      final known = _birthdayOf(record);
      if (record == null || height < 0 || (known != null && known <= height)) {
        return const Ok(null);
      }
      final result = await _storage.writeBackend(
        jsonEncode({...record, _birthdayKey: height}),
      );
      if (result case Err(:final failure)) {
        return Err(
          SilentUnexpected('SP birthday save failed: ${failure.logMessage}'),
        );
      }
      return const Ok(null);
    } catch (e) {
      return Err(SilentUnexpected('SP birthday save failed: ${e.runtimeType}'));
    }
  });

  /// Runs [write] after the writes already asked for.
  Future<Result<void, SilentFailure>> _inTurn(
    Future<Result<void, SilentFailure>> Function() write,
  ) {
    final result = _lastWrite.then((_) => write());
    _lastWrite = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  /// The stored record, or `Ok(null)` when there is none or it is not a JSON
  /// object ([fetch] reports that case). A failed read is reported as the
  /// failure of [operation].
  Future<Result<Map<String, dynamic>?, SilentFailure>> _record(
    String operation,
  ) async {
    switch (await _storage.readBackend()) {
      case Err(:final failure):
        return Err(
          SilentUnexpected('$operation failed: ${failure.logMessage}'),
        );
      case Ok(:final value):
        if (value == null || value.isEmpty) return const Ok(null);
        try {
          final json = jsonDecode(value);
          return Ok(json is Map<String, dynamic> ? json : null);
        } on FormatException {
          return const Ok(null);
        }
    }
  }

  static int? _birthdayOf(Map<String, dynamic>? record) {
    final value = record?[_birthdayKey];
    return value is int && value >= 0 ? value : null;
  }
}

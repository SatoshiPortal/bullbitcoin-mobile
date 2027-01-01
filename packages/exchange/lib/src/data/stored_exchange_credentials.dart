import 'dart:convert';

import 'package:bull_logger/bull_logger.dart';
import 'package:primitives/primitives.dart';
import 'package:synchronized/synchronized.dart';

import '../domain/entities/exchange_api_key.dart';
import '../domain/exchange_environment.dart';
import '../domain/exchange_failure.dart';
import '../setup/exchange_credentials.dart';
import 'exchange_api_key_mapper.dart';
import 'storage/exchange_credential_storage.dart';

/// Owns credential persistence in the module database and maps storage
/// exceptions without logging their payload. A read failure is never a
/// signed-out state.
class StoredExchangeCredentials implements ExchangeCredentials {
  final ExchangeCredentialStorage _storage;
  final _mutationLocks = <ExchangeEnvironment, Lock>{};
  final _readFailureTypes = <ExchangeEnvironment, Type>{};

  StoredExchangeCredentials({required this._storage});

  Lock _mutationLock(ExchangeEnvironment environment) =>
      _mutationLocks.putIfAbsent(environment, Lock.new);

  @override
  Future<Result<String?, ExchangeFailure>> readActiveApiKey({
    required ExchangeEnvironment environment,
  }) async {
    final result = await _readActiveApiKey(environment: environment);
    if (result case Err(:final failure)) {
      if (_readFailureTypes[environment] != failure.runtimeType) {
        _readFailureTypes[environment] = failure.runtimeType;
        log.warning(
          'Exchange credential read failed: env=${environment.name}',
          error: failure.runtimeType,
        );
      }
    } else if (_readFailureTypes.remove(environment) != null) {
      log.fine('Exchange credential read recovered: env=${environment.name}');
    }
    return result;
  }

  Future<Result<String?, ExchangeFailure>> _readActiveApiKey({
    required ExchangeEnvironment environment,
  }) async {
    final String? stored;
    try {
      stored = await _storage.readApiKeyRecord(environment: environment);
    } on Exception {
      return const Err(ExchangeCredentialReadFailure());
    }
    if (stored == null || stored.isEmpty) return const Ok(null);
    try {
      // Authentication deliberately ignores account metadata and timestamps.
      return switch (jsonDecode(stored)) {
        {'key': final String key, 'isActive': final bool active}
            when ExchangeApiKey.isValidKey(key) =>
          Ok(active ? key : null),
        _ => const Err(ExchangeApiKeyInvalidFailure()),
      };
    } on FormatException {
      // FormatException embeds its source; report only the modeled failure type.
      return const Err(ExchangeApiKeyInvalidFailure());
    }
  }

  @override
  Future<Result<void, ExchangeFailure>> saveApiKey(
    ExchangeApiKey apiKey, {
    required ExchangeEnvironment environment,
  }) => _mutationLock(environment).synchronized(() async {
    try {
      final apiKeyModel = ExchangeApiKeyMapper.toModel(apiKey);

      await _storage.writeApiKeyRecord(
        jsonEncode(apiKeyModel.toJson()),
        environment: environment,
      );
      log.fine('Exchange credential stored: env=${environment.name}');
      return const Ok(null);
    } on Exception catch (e, st) {
      log.warning(
        'Exchange credential write failed: env=${environment.name}',
        error: e.runtimeType,
        trace: st,
      );
      return Err(ExchangeApiKeySaveFailure('store failed: ${e.runtimeType}'));
    }
  });

  @override
  Future<Result<void, ExchangeFailure>> deleteApiKey({
    required ExchangeEnvironment environment,
  }) => _mutationLock(environment).synchronized(() async {
    try {
      await _storage.writeApiKeyRecord(null, environment: environment);
      log.fine('Exchange credential removed: env=${environment.name}');
      return const Ok(null);
    } on Exception catch (e, st) {
      log.warning(
        'Exchange credential deletion failed: env=${environment.name}',
        error: e.runtimeType,
        trace: st,
      );
      return Err(
        ExchangeApiKeyDeleteFailure('delete failed: ${e.runtimeType}'),
      );
    }
  });
}

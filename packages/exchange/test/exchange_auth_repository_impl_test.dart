import 'fixtures/legacy_access.dart';

import 'package:exchange/setup.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dart:convert';
import 'dart:async';

import 'package:primitives/primitives.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/testing.dart';
import 'package:flutter_test/flutter_test.dart';

const fields = {
  'id': 'id',
  'key': 'synthetic-key',
  'name': 'name',
  'userId': 'user',
  'isActive': true,
  'createdAt': 0,
  'updatedAt': 0,
};

ExchangeAuthRepositoryImpl _repository(Future<Object> Function() response) =>
    ExchangeAuthRepositoryImpl(
      datasource: ExchangeWebAuthDatasource(
        signInUrl: _authUrl(ExchangeEnvironment.testnet),
        evaluateJavaScript: (_) => response(),
        isOpen: () => true,
      ),
    );

class _Keys extends Fake implements ExchangeCredentials {
  @override
  Future<Result<String?, ExchangeFailure>> readActiveApiKey({
    required ExchangeEnvironment environment,
  }) async => const Ok(null);
  @override
  Future<Result<void, ExchangeFailure>> deleteApiKey({
    required ExchangeEnvironment environment,
  }) async {
    saved = null;
    return const Ok(null);
  }

  ExchangeApiKey? saved;
  var writes = 0;
  Completer<void>? writeGate;
  final writeStarted = Completer<void>();
  ExchangeEnvironment? savedEnvironment;
  Result<void, ExchangeFailure> result = const Ok(null);
  @override
  Future<Result<void, ExchangeFailure>> saveApiKey(
    ExchangeApiKey key, {
    required ExchangeEnvironment environment,
  }) async {
    writes++;
    if (!writeStarted.isCompleted) {
      writeStarted.complete();
    }
    await writeGate?.future;
    saved = key;
    savedEnvironment = environment;
    return result;
  }
}

Future<ExchangeAccessLifecycle> _access(
  _Keys keys,
  ExchangeEnvironment environment,
) async {
  final access = legacyAccessForTesting(
    apiKeyRepository: keys,
    readEnvironment: () async => environment,
    platformAllowed: () async => true,
    disconnectNotifications: () async {},
    clearCookies: () async {},
  );
  final _ = await access.enable();
  return access;
}

Uri _authUrl(ExchangeEnvironment environment) => Uri.parse(
  environment == ExchangeEnvironment.testnet
      ? ExchangeDefaults.bbAuthTestUrl
      : ExchangeDefaults.bbAuthUrl,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test(
    'support authentication remains allowed when platform trading is hidden',
    () async {
      SharedPreferences.setMockInitialValues({
        'exchange_access': '{"enabled":true,"signOutPending":false}',
      });
      final keys = _Keys();
      final access = legacyAccessForTesting(
        apiKeyRepository: keys,
        readEnvironment: () async => ExchangeEnvironment.mainnet,
        platformAllowed: () async => false,
        disconnectNotifications: () async {},
        clearCookies: () async {},
      );
      final _ = await access.resolve();
      final result = await CompleteExchangeAuthenticationUsecase(
        authRepository: _repository(() async => fields),
        access: access,
        environment: ExchangeEnvironment.mainnet,
      ).execute(isCurrent: () => true);
      expect(result, isA<Ok<void, ExchangeFailure>>());
      expect(keys.writes, 1);
    },
  );

  test(
    'support can prepare login while ordinary activation is platform-blocked',
    () async {
      final keys = _Keys();
      final access = legacyAccessForTesting(
        apiKeyRepository: keys,
        readEnvironment: () async => ExchangeEnvironment.mainnet,
        platformAllowed: () async => false,
        disconnectNotifications: () async {},
        clearCookies: () async {},
      );
      final _ = await access.resolve();
      expect(await access.enable(), isA<Err<void, ExchangeFailure>>());
      expect(
        await access.enable(forSupport: true),
        isA<Ok<void, ExchangeFailure>>(),
      );
      final result = await CompleteExchangeAuthenticationUsecase(
        authRepository: _repository(() async => fields),
        access: access,
        environment: ExchangeEnvironment.mainnet,
      ).execute(isCurrent: () => true);
      expect(result, isA<Ok<void, ExchangeFailure>>());
      expect(keys.writes, 1);
    },
  );

  test('invalid auth is sanitized at the repository boundary', () async {
    final result = await _repository(
      () async => throw Exception('synthetic-private-value'),
    ).generateApiKey();
    expect(result, isA<Err<ExchangeApiKey, ExchangeFailure>>());
    expect(
      (result as Err<ExchangeApiKey, ExchangeFailure>).failure.logMessage,
      isNot(contains('synthetic-private-value')),
    );
  });
  for (final payload in <String, Object>{
    'bare': fields,
    'apiKey': {'apiKey': fields},
    'result': {
      'result': {'apiKey': fields},
    },
    'data': {
      'data': {'apiKey': fields},
    },
    'json': jsonEncode({'apiKey': fields}),
    'webview-quoted-json': jsonEncode(jsonEncode({'apiKey': fields})),
  }.entries) {
    test('decodes ${payload.key} at the repository boundary', () async {
      final result = await _repository(() async => payload.value)
          .generateApiKey();
      switch (result) {
        case Ok(:final value):
          expect(value.key, 'synthetic-key');
          expect(value.createdAt, 0);
          expect(value.toString(), isNot(contains(value.key)));
        case Err():
          fail('Expected a validated credential');
      }
    });
  }

  test(
    'ISO metadata keeps the existing timestamp storage representation',
    () async {
      final record = {
        ...fields,
        'createdAt': '2026-10-20T12:00:00Z',
        'updatedAt': '2026-10-20T13:00:00Z',
        'lastUsedAt': '2026-10-20T14:00:00Z',
        'expiresAt': '2000-01-01T00:00:00Z',
      };
      final response = jsonEncode(jsonEncode({'apiKey': record}));
      final result = await _repository(() async => response).generateApiKey();
      switch (result) {
        case Ok(:final value):
          expect(
            value.createdAt,
            DateTime.utc(2026, 10, 20, 12).millisecondsSinceEpoch,
          );
          expect(
            value.lastUsedAt,
            DateTime.utc(2026, 10, 20, 14).millisecondsSinceEpoch,
          );
          expect(value.expiresAt, DateTime.utc(2000).millisecondsSinceEpoch);
        case Err():
          fail('An active credential must not gain a new expiry policy');
      }
    },
  );

  for (final payload in <Object>[
    {'error': 'refused'},
    jsonEncode({'error': 'refused'}),
    jsonEncode(jsonEncode({'error': 'refused'})),
  ]) {
    test(
      'an error envelope defers authentication without writing a key',
      () async {
        final keys = _Keys();
        final usecase = CompleteExchangeAuthenticationUsecase(
          authRepository: _repository(() async => payload),
          access: await _access(keys, ExchangeEnvironment.testnet),
          environment: ExchangeEnvironment.testnet,
        );
        final result = await usecase.execute(isCurrent: () => true);
        expect(
          result,
          isA<Err<void, ExchangeFailure>>().having(
            (r) => r.failure,
            'failure',
            isA<ExchangeAuthenticationDeferredFailure>(),
          ),
        );
        expect(keys.writes, 0);
      },
    );
  }

  for (final payload in <Object>[
    'broken synthetic-key',
    'null',
    [],
    {...fields, 'key': ''},
    {...fields, 'key': 'synthetic\r\nheader'},
    {...fields, 'isActive': false},
    {...fields, 'isActive': 'true'},
    {...fields, 'createdAt': 'broken'},
    {...fields, 'expiresAt': []},
  ]) {
    test(
      'invalid auth input is a sanitized failure: ${payload.runtimeType}',
      () async {
        final result = await _repository(() async => payload).generateApiKey();
        expect(
          result,
          isA<Err<ExchangeApiKey, ExchangeFailure>>().having(
            (r) => r.failure,
            'failure',
            isA<ExchangeAuthenticationFailure>(),
          ),
        );
        if (result case Err(:final failure)) {
          expect(failure.logMessage, isNot(contains('synthetic-key')));
        }
      },
    );
  }

  test(
    'platform exceptions become failures; programmer errors propagate',
    () async {
      expect(
        await _repository(() async => throw Exception('synthetic-key'))
            .generateApiKey(),
        isA<Err<ExchangeApiKey, ExchangeFailure>>(),
      );
      await expectLater(
        _repository(() async => throw StateError('bug')).generateApiKey(),
        throwsStateError,
      );
    },
  );

  test('the operation persists in its original session environment', () async {
    final keys = _Keys();
    for (final environment in [
      ExchangeEnvironment.testnet,
      ExchangeEnvironment.mainnet,
    ]) {
      final usecase = CompleteExchangeAuthenticationUsecase(
        authRepository: _repository(() async => fields),
        access: await _access(keys, environment),
        environment: environment,
      );
      expect(
        await usecase.execute(isCurrent: () => true),
        isA<Ok<void, ExchangeFailure>>(),
      );
      expect(keys.savedEnvironment, environment);
      expect(keys.saved?.key, 'synthetic-key');
    }
  });

  test('a storage failure stays distinct from failed authentication', () async {
    final keys = _Keys()..result = const Err(ExchangeApiKeySaveFailure());
    final result = await CompleteExchangeAuthenticationUsecase(
      authRepository: _repository(() async => fields),
      access: await _access(keys, ExchangeEnvironment.testnet),
      environment: ExchangeEnvironment.testnet,
    ).execute(isCurrent: () => true);
    expect(
      result,
      isA<Err<void, ExchangeFailure>>().having(
        (r) => r.failure,
        'failure',
        isA<ExchangeApiKeyStorageFailure>(),
      ),
    );
  });

  for (final closeBefore in [true, false]) {
    test(
      'closing ${closeBefore ? 'before' : 'during'} generation prevents persistence',
      () async {
        var open = !closeBefore;
        var calls = 0;
        final keys = _Keys();
        final datasource = ExchangeWebAuthDatasource(
          signInUrl: _authUrl(ExchangeEnvironment.testnet),
          evaluateJavaScript: (_) async {
            calls++;
            open = false;
            return fields;
          },
          isOpen: () => open,
        );
        final result = await CompleteExchangeAuthenticationUsecase(
          authRepository: ExchangeAuthRepositoryImpl(datasource: datasource),
          access: await _access(keys, ExchangeEnvironment.testnet),
          environment: ExchangeEnvironment.testnet,
        ).execute(isCurrent: () => true);
        expect(result, isA<Err<void, ExchangeFailure>>());
        expect(keys.saved, isNull);
        expect(calls, closeBefore ? 0 : 1);
      },
    );
  }

  test(
    'concurrent completion requests generate and store one credential',
    () async {
      final response = Completer<Object>();
      var calls = 0;
      final keys = _Keys();
      final usecase = CompleteExchangeAuthenticationUsecase(
        authRepository: _repository(() {
          calls++;
          return response.future;
        }),
        access: await _access(keys, ExchangeEnvironment.testnet),
        environment: ExchangeEnvironment.testnet,
      );
      final first = usecase.execute(isCurrent: () => true);
      final second = usecase.execute(isCurrent: () => true);
      response.complete(fields);
      expect(await first, isA<Ok<void, ExchangeFailure>>());
      expect(await second, isA<Ok<void, ExchangeFailure>>());
      expect(calls, 1);
      expect(keys.writes, 1);
    },
  );

  test('duplicate cannot revive the cancelled first scope', () async {
    final response = Completer<Object>();
    final keys = _Keys();
    var current = true;
    var calls = 0;
    final started = Completer<void>();
    final usecase = CompleteExchangeAuthenticationUsecase(
      authRepository: _repository(() {
        calls++;
        started.complete();
        return response.future;
      }),
      access: await _access(keys, ExchangeEnvironment.testnet),
      environment: ExchangeEnvironment.testnet,
    );
    final first = usecase.execute(isCurrent: () => current);
    await started.future;
    current = false;
    final duplicate = usecase.execute(isCurrent: () => true);
    response.complete(fields);
    expect(await first, isA<Err<void, ExchangeFailure>>());
    expect(await duplicate, isA<Err<void, ExchangeFailure>>());
    expect(calls, 1);
    expect(keys.writes, 0);
  });

  test(
    'closing the view cannot delete a credential whose write already started',
    () async {
      final gate = Completer<void>();
      final keys = _Keys()..writeGate = gate;
      var current = true;
      final usecase = CompleteExchangeAuthenticationUsecase(
        authRepository: _repository(() async => fields),
        access: await _access(keys, ExchangeEnvironment.testnet),
        environment: ExchangeEnvironment.testnet,
      );
      final result = usecase.execute(isCurrent: () => current);
      await keys.writeStarted.future;
      current = false;
      gate.complete();
      expect(await result, isA<Ok<void, ExchangeFailure>>());
      expect(keys.saved, isNotNull);
    },
  );

  test('a failed authentication attempt can be explicitly retried', () async {
    var calls = 0;
    final keys = _Keys();
    final usecase = CompleteExchangeAuthenticationUsecase(
      authRepository: _repository(
        () async => ++calls == 1 ? {'error': 'refused'} : fields,
      ),
      access: await _access(keys, ExchangeEnvironment.testnet),
      environment: ExchangeEnvironment.testnet,
    );
    expect(
      await usecase.execute(isCurrent: () => true),
      isA<Err<void, ExchangeFailure>>(),
    );
    expect(
      await usecase.execute(isCurrent: () => true),
      isA<Ok<void, ExchangeFailure>>(),
    );
    expect(calls, 2);
    expect(keys.writes, 1);
  });

  test('the adapter uses the captured auth endpoint', () async {
    for (final environment in [
      ExchangeEnvironment.testnet,
      ExchangeEnvironment.mainnet,
    ]) {
      String? script;
      final datasource = ExchangeWebAuthDatasource(
        signInUrl: _authUrl(environment),
        evaluateJavaScript: (js) async {
          script = js;
          return '{}';
        },
        isOpen: () => true,
      );
      await datasource.generateApiKeyResponse();
      final base = _authUrl(environment);
      expect(script, contains(jsonEncode('$base/api/generate-api-key')));
      expect(script, contains('xhr.withCredentials = true'));
      expect(script, contains("apiKeyName: 'bullbitcoin-mobile-'"));
      expect(script, isNot(contains('test-key-')));
    }
  });
}

import 'dart:convert';

import 'package:exchange/exchange.dart';
import 'package:exchange/setup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/legacy_access.dart';

class _Keys extends Mock implements ExchangeCredentials {}

ExchangeApiKey _apiKey(String id, String secret) =>
    switch (ExchangeApiKey.create(
      id: id,
      key: secret,
      name: 'key-$id',
      userId: 'user-$id',
      isActive: true,
      createdAt: 1000,
      updatedAt: 1000,
    )) {
      Ok(:final value) => value,
      Err(:final failure) => throw StateError('invalid test key: $failure'),
    };

void main() {
  setUpAll(() => registerFallbackValue(ExchangeEnvironment.mainnet));

  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(_apiKey('fallback', 'fallback-secret-key'));
  });

  group('ExchangeAccessLifecycle expiry journal', () {
    test('a rejected regtest key is removed alone, also when it had to wait '
        'for the next start', () async {
      SharedPreferences.setMockInitialValues({
        'exchange_access': '{"enabled":true,"signOutPending":false,"expiryPendingRegtest":true}',
      });
      final keys = _Keys();
      when(() => keys.readActiveApiKey(environment: any(named: 'environment')))
          .thenAnswer((_) async => const Ok('mainnet-key'));
      when(() => keys.deleteApiKey(environment: any(named: 'environment')))
          .thenAnswer((_) async => const Ok(null));
      final access = legacyAccessForTesting(
        apiKeyRepository: keys,
        readEnvironment: () async => ExchangeEnvironment.mainnet,
        platformAllowed: () async => true,
        disconnectNotifications: () async {},
        clearCookies: () async {},
      );

      expect(await access.resolve(), isA<Ok<void, ExchangeFailure>>());

      expect(access.session?.environment, ExchangeEnvironment.mainnet);
      verify(() => keys.deleteApiKey(environment: ExchangeEnvironment.regtest))
          .called(1);
      verifyNever(
        () => keys.deleteApiKey(environment: ExchangeEnvironment.mainnet),
      );
      final stored = (await SharedPreferences.getInstance()).getString(
        'exchange_access',
      );
      expect(jsonDecode(stored ?? ''), {
        'enabled': true,
        'signOutPending': false,
      });
    });

    test('backward-compatible read decodes legacy preference JSON without expiryPending fields', () async {
      SharedPreferences.setMockInitialValues({
        'exchange_access': '{"enabled":true,"signOutPending":false}',
      });
      final keys = _Keys();
      when(
        () => keys.readActiveApiKey(environment: ExchangeEnvironment.mainnet),
      ).thenAnswer((_) async => const Ok('mainnet-key'));

      final lifecycle = legacyAccessForTesting(
        apiKeyRepository: keys,
        readEnvironment: () async => ExchangeEnvironment.mainnet,
        platformAllowed: () async => true,
        disconnectNotifications: () async {},
        clearCookies: () async {},
      );

      final _ = await lifecycle.resolve();
      expect(lifecycle.current, isA<ExchangeAccessSignedIn>());
      verifyNever(
        () => keys.deleteApiKey(environment: any(named: 'environment')),
      );
    });

    test('testnet expireSession failure sets expiryPendingTestnet only, blocks readmission on restart, and preserves mainnet', () async {
      SharedPreferences.setMockInitialValues({
        'exchange_access': '{"enabled":true,"signOutPending":false}',
      });
      final keys = _Keys();
      when(
        () => keys.readActiveApiKey(environment: ExchangeEnvironment.testnet),
      ).thenAnswer((_) async => const Ok('stale-testnet-key'));
      when(
        () => keys.readActiveApiKey(environment: ExchangeEnvironment.mainnet),
      ).thenAnswer((_) async => const Ok('valid-mainnet-key'));
      when(() => keys.deleteApiKey(environment: ExchangeEnvironment.testnet))
          .thenAnswer((_) async => const Err(ExchangeApiKeyDeleteFailure()));
      when(() => keys.deleteApiKey(environment: ExchangeEnvironment.mainnet))
          .thenAnswer((_) async => const Ok(null));

      final lifecycle1 = legacyAccessForTesting(
        apiKeyRepository: keys,
        readEnvironment: () async => ExchangeEnvironment.testnet,
        platformAllowed: () async => true,
        disconnectNotifications: () async {},
        clearCookies: () async {},
      );
      final _ = await lifecycle1.resolve();
      expect(lifecycle1.current, isA<ExchangeAccessSignedIn>());
      final epoch =
          (lifecycle1.current as ExchangeAccessSignedIn).session.epoch;

      final _ = await lifecycle1.expireSession(
        environment: ExchangeEnvironment.testnet,
        epoch: epoch,
      );
      expect(lifecycle1.current, isA<ExchangeAccessExpiring>());

      final prefs = await SharedPreferences.getInstance();
      final raw = jsonDecode(
        prefs.getString('exchange_access')!,
      ) as Map<String, Object?>;
      expect(raw['expiryPendingTestnet'], isTrue);
      expect(raw['expiryPendingMainnet'] ?? false, isFalse);

      // Simulate app restart while deleteApiKey(environment: ExchangeEnvironment.testnet) still fails:
      // testnet must NOT readmit the stale key!
      final lifecycle2 = legacyAccessForTesting(
        apiKeyRepository: keys,
        readEnvironment: () async => ExchangeEnvironment.testnet,
        platformAllowed: () async => true,
        disconnectNotifications: () async {},
        clearCookies: () async {},
      );
      final _ = await lifecycle2.resolve();
      expect(lifecycle2.current, isA<ExchangeAccessCredentialUnreadable>());
      verifyNever(
        () => keys.deleteApiKey(environment: ExchangeEnvironment.mainnet),
      );

      // Mainnet must remain unaffected and signed in.
      final lifecycleMainnet = legacyAccessForTesting(
        apiKeyRepository: keys,
        readEnvironment: () async => ExchangeEnvironment.mainnet,
        platformAllowed: () async => true,
        disconnectNotifications: () async {},
        clearCookies: () async {},
      );
      final _ = await lifecycleMainnet.resolve();
      expect(lifecycleMainnet.current, isA<ExchangeAccessSignedIn>());

      // Now deleteApiKey(environment: ExchangeEnvironment.testnet) succeeds on the next restart.
      when(() => keys.deleteApiKey(environment: ExchangeEnvironment.testnet))
          .thenAnswer((_) async => const Ok(null));
      when(
        () => keys.readActiveApiKey(environment: ExchangeEnvironment.testnet),
      ).thenAnswer((_) async => const Ok(null));

      final lifecycle3 = legacyAccessForTesting(
        apiKeyRepository: keys,
        readEnvironment: () async => ExchangeEnvironment.testnet,
        platformAllowed: () async => true,
        disconnectNotifications: () async {},
        clearCookies: () async {},
      );
      final _ = await lifecycle3.resolve();
      expect(lifecycle3.current, isA<ExchangeAccessSignedOut>());
      final rawAfter = jsonDecode(
        prefs.getString('exchange_access')!,
      ) as Map<String, Object?>;
      expect(rawAfter['expiryPendingTestnet'] ?? false, isFalse);
    });

    test('enable() refuses to readmit expired key without restart when deletion fails', () async {
      SharedPreferences.setMockInitialValues({
        'exchange_access': '{"enabled":false,"signOutPending":false,"expiryPendingTestnet":true}',
      });
      final keys = _Keys();
      when(
        () => keys.readActiveApiKey(environment: ExchangeEnvironment.testnet),
      ).thenAnswer((_) async => const Ok('stale-testnet-key'));
      when(() => keys.deleteApiKey(environment: ExchangeEnvironment.testnet))
          .thenAnswer((_) async => const Err(ExchangeApiKeyDeleteFailure()));

      final lifecycle = legacyAccessForTesting(
        apiKeyRepository: keys,
        readEnvironment: () async => ExchangeEnvironment.testnet,
        platformAllowed: () async => true,
        disconnectNotifications: () async {},
        clearCookies: () async {},
      );
      final _ = await lifecycle.resolve();

      final enabled = await lifecycle.enable();
      expect(enabled, isA<Err<void, ExchangeFailure>>());
      expect(lifecycle.current, isNot(isA<ExchangeAccessSignedIn>()));
      verify(() => keys.deleteApiKey(environment: ExchangeEnvironment.testnet))
          .called(greaterThan(0));
    });

    test('completeAuthentication keeps expiryPending set if saveApiKey fails, and clears it once saveApiKey succeeds', () async {
      SharedPreferences.setMockInitialValues({
        'exchange_access': '{"enabled":true,"signOutPending":false,"expiryPendingTestnet":true}',
      });
      final keys = _Keys();
      final newKey = _apiKey('new-1', 'new-secret-key-1234567890');
      when(() => keys.deleteApiKey(environment: ExchangeEnvironment.testnet))
          .thenAnswer((_) async => const Err(ExchangeApiKeyDeleteFailure()));
      when(
        () => keys.saveApiKey(any(), environment: ExchangeEnvironment.testnet),
      ).thenAnswer((_) async => const Err(ExchangeApiKeySaveFailure()));
      when(
        () => keys.readActiveApiKey(environment: ExchangeEnvironment.testnet),
      ).thenAnswer((_) async => const Ok('stale-testnet-key'));

      final lifecycle = legacyAccessForTesting(
        apiKeyRepository: keys,
        readEnvironment: () async => ExchangeEnvironment.testnet,
        platformAllowed: () async => true,
        disconnectNotifications: () async {},
        clearCookies: () async {},
      );
      final _ = await lifecycle.resolve();

      final failedAuth = await lifecycle.completeAuthentication(
        generateApiKey: () async => Ok(newKey),
        environment: ExchangeEnvironment.testnet,
        isCurrent: () => true,
      );
      expect(failedAuth, isA<Err<void, ExchangeFailure>>());
      final prefs = await SharedPreferences.getInstance();
      final rawAfterFail = jsonDecode(
        prefs.getString('exchange_access')!,
      ) as Map<String, Object?>;
      expect(rawAfterFail['expiryPendingTestnet'], isTrue);

      // Now deleteApiKey + saveApiKey succeed -> 3-step sequence clears
      // expiryPendingTestnet and survives restart cleanly as SignedIn.
      when(() => keys.deleteApiKey(environment: ExchangeEnvironment.testnet))
          .thenAnswer((_) async => const Ok(null));
      when(
        () => keys.saveApiKey(any(), environment: ExchangeEnvironment.testnet),
      ).thenAnswer((_) async => const Ok(null));
      when(
        () => keys.readActiveApiKey(environment: ExchangeEnvironment.testnet),
      ).thenAnswer((_) async => Ok(newKey.key));

      final okAuth = await lifecycle.completeAuthentication(
        generateApiKey: () async => Ok(newKey),
        environment: ExchangeEnvironment.testnet,
        isCurrent: () => true,
      );
      expect(okAuth, isA<Ok<void, ExchangeFailure>>());
      expect(lifecycle.current, isA<ExchangeAccessSignedIn>());

      final rawAfterOk = jsonDecode(
        prefs.getString('exchange_access')!,
      ) as Map<String, Object?>;
      expect(rawAfterOk['expiryPendingTestnet'] ?? false, isFalse);

      final restarted = legacyAccessForTesting(
        apiKeyRepository: keys,
        readEnvironment: () async => ExchangeEnvironment.testnet,
        platformAllowed: () async => true,
        disconnectNotifications: () async {},
        clearCookies: () async {},
      );
      final _ = await restarted.resolve();
      expect(restarted.current, isA<ExchangeAccessSignedIn>());
    });
  });
}

import 'dart:async';

import 'package:bull_ark/bull_ark.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:silent/silent.dart';

class _Preferences extends Mock implements Preferences {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SharedPreferencesAsyncPlatform? previous;

  setUp(() {
    previous = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });
  tearDown(() => SharedPreferencesAsyncPlatform.instance = previous);

  Preferences preferences({
    required Environment network,
    required bool superuser,
    required bool experimental,
  }) {
    final preferences = _Preferences();
    final state = (
      environment: network,
      isSuperuser: superuser,
      isDevModeEnabled: experimental,
    );
    when(preferences.readDeveloperEnvironment)
        .thenAnswer((_) async => Ok(state));
    when(preferences.watchDeveloperEnvironment)
        .thenAnswer((_) => const Stream.empty());
    return preferences;
  }

  for (final network in [
    Environment.mainnet,
    Environment.testnet,
    Environment.regtest,
  ]) {
    for (final superuser in [false, true]) {
      for (final experimental in [false, true]) {
        for (final feature in [false, true]) {
          test(
            '$network superuser=$superuser experimental=$experimental feature=$feature',
            () async {
              final storage = SharedPreferencesAsync();
              await storage.setBool('ark.experimental.enabled', feature);
              await storage.setBool('silent.experimental.enabled', feature);
              final settings = preferences(
                network: network,
                superuser: superuser,
                experimental: experimental,
              );
              final ark = await ArkAvailability.open(settings);
              final silent = await SilentAvailability.open(settings);
              addTearDown(ark.close);
              addTearDown(silent.close);
              final developer = superuser && experimental;
              final regtest = network == Environment.regtest;
              expect(ark.showSwitch, developer && regtest);
              expect(silent.showSwitch, developer && !regtest);
              expect(ark.effective.value, developer && regtest && feature);
              expect(silent.effective.value, developer && !regtest && feature);
            },
          );
        }
      }
    }
  }

  test(
    'an absent flag defaults on without a write; Ark off persists',
    () async {
      final settings = preferences(
        network: Environment.regtest,
        superuser: true,
        experimental: true,
      );
      final ark = await ArkAvailability.open(settings);
      addTearDown(ark.close);
      final storage = SharedPreferencesAsync();
      expect(ark.effective.value, true);
      expect(await storage.getKeys(), isEmpty);
      expect(await ark.setEnabled(false), isA<Ok<void, ArkFailure>>());
      expect(ark.showSwitch, true);
      expect(ark.effective.value, false);
      final reopened = await ArkAvailability.open(settings);
      addTearDown(reopened.close);
      expect(reopened.effective.value, false);
    },
  );

  test(
    'Silent blocks admission during revoke and preserves the flag on failure',
    () async {
      final settings = preferences(
        network: Environment.testnet,
        superuser: true,
        experimental: true,
      );
      final silent = await SilentAvailability.open(settings);
      addTearDown(silent.close);
      final storage = SharedPreferencesAsync();
      const failure = SilentUnexpected('fixture');
      var revocations = 0;
      final refused = await silent.setEnabled(
        false,
        revoke: () async {
          revocations++;
          expect(silent.effective.value, false);
          expect(silent.showSwitch, true);
          expect(await storage.getKeys(), isEmpty);
          return const Err(failure);
        },
      );
      expect(
        refused,
        isA<Err<void, SilentFailure>>().having(
          (err) => err.failure,
          'failure',
          same(failure),
        ),
      );
      expect(silent.effective.value, true);
      expect(await storage.getKeys(), isEmpty);
      expect(
        await silent.setEnabled(
          false,
          revoke: () async {
            revocations++;
            return const Ok(null);
          },
        ),
        isA<Ok<void, SilentFailure>>(),
      );
      expect(revocations, 2);
      expect(silent.effective.value, false);
      expect(await storage.getBool('silent.experimental.enabled'), false);
    },
  );

  test('consent changes hide navigation without writing an opt-out', () async {
    final settings = _Preferences();
    final changes =
        StreamController<
          Result<DeveloperEnvironmentPreferences, PreferencesFailure>
        >.broadcast(sync: true);
    addTearDown(changes.close);
    const before = (
      environment: Environment.regtest,
      isSuperuser: true,
      isDevModeEnabled: true,
    );
    when(settings.readDeveloperEnvironment)
        .thenAnswer((_) async => const Ok(before));
    when(settings.watchDeveloperEnvironment).thenAnswer((_) => changes.stream);
    final ark = await ArkAvailability.open(settings);
    addTearDown(ark.close);
    var calls = 0;
    final accounts = ArkAccountsFacade((_) async {
      calls++;
      return const Ok([]);
    }, availability: ark.effective);
    expect(await accounts.listEnabled(BitcoinNetwork.regtest), isA<Ok>());
    changes.add(
      const Ok((
        environment: Environment.regtest,
        isSuperuser: true,
        isDevModeEnabled: false,
      )),
    );
    expect(ark.effective.value, false);
    expect(await accounts.listEnabled(BitcoinNetwork.regtest), isA<Ok>());
    expect(calls, 1);
    expect(await SharedPreferencesAsync().getKeys(), isEmpty);
    changes.add(const Ok(before));
    expect(ark.effective.value, true);
  });
}

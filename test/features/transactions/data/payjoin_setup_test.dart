import 'package:preferences/preferences.dart';
import 'package:transactions/setup.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:legacy_storage/coordination.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:sync/setup.dart' show InputReservation, InputReservationPort;
import 'package:sync/sync.dart' show SyncFailure;

class _Settings extends Mock implements Preferences {}

void _registerSettings(GetIt locator) {
  final settings = _Settings();
  when(settings.fetch).thenAnswer(
    (_) async => Ok(
      const SettingsEntity(
        environment: Environment.mainnet,
        bitcoinUnit: BitcoinUnit.sats,
        currencyCode: 'CAD',
      ),
    ),
  );
  locator.registerSingleton<Preferences>(settings);
}

void main() {
  // One runtime serves every network, so the selected environment is not a
  // family the runtime could go stale against: a settings change retries the
  // same store instead of refusing the build.
  test('a settings change never revokes the Payjoin runtime', () async {
    final locator = GetIt.asNewInstance();
    final settings = _Settings();
    var environment = Environment.regtest;
    when(settings.fetch).thenAnswer(
      (_) async => Ok(
        SettingsEntity(
          environment: environment,
          bitcoinUnit: BitcoinUnit.sats,
          currencyCode: 'CAD',
        ),
      ),
    );
    locator.registerSingleton<Preferences>(settings);
    var opens = 0;
    locator.registerLazySingleton<RuntimeAdmission>(() {
      opens++;
      throw StateError('storage unavailable');
    });
    addTearDown(locator.reset);
    mountPayjoin(locator, startRecovery: false);
    final lifecycle = locator<PayjoinLifecycle>();
    expect(await lifecycle.resume(), isA<Err<void, PayjoinFailure>>());
    expect(opens, 1);
    environment = Environment.mainnet;
    final second = await lifecycle.resume();
    // The store was opened again and failed on its own terms, rather than the
    // runtime answering from a stale launch-time family.
    expect(
      second,
      isA<Err<void, PayjoinFailure>>().having(
        (value) => value.failure,
        'failure',
        isA<PayjoinUnexpectedFailure>().having(
          (failure) => failure.logMessage,
          'logMessage',
          contains('storage unavailable'),
        ),
      ),
    );
    expect(opens, 2, reason: 'the same store was retried, not revoked');
    await lifecycle.dispose();
  });

  for (final startRecovery in [false, true]) {
    test(
      'setup registers roles before deferred recovery ($startRecovery)',
      () async {
        final locator = GetIt.asNewInstance();
        _registerSettings(locator);
        addTearDown(locator.reset);
        var openAttempts = 0;
        locator.registerLazySingleton<RuntimeAdmission>(() {
          openAttempts++;
          throw StateError('storage unavailable');
        });
        mountPayjoin(locator, startRecovery: startRecovery);
        expect(openAttempts, 0);
        final payjoin = locator<Payjoin>();
        expect(locator<PayjoinSender>(), same(payjoin.sender));
        expect(locator<PayjoinReceiver>(), same(payjoin.receiver));
        expect(locator<PayjoinSessions>(), same(payjoin.sessions));
        expect(locator<PayjoinPolicyAccess>(), same(payjoin.policy));
        expect(locator<PayjoinDiagnostics>(), same(payjoin.diagnostics));
        await Future<void>.delayed(Duration.zero);
        expect(openAttempts, startRecovery ? 1 : 0);
        await locator<PayjoinLifecycle>().dispose();
      },
    );
  }

  test('an invalid regtest host does not revoke the shared runtime', () async {
    final locator = GetIt.asNewInstance();
    _registerSettings(locator);
    addTearDown(locator.reset);
    locator.registerLazySingleton<RuntimeAdmission>(
      () => throw StateError('storage unavailable'),
    );
    mountPayjoin(
      locator,
      startRecovery: false,
      regtestProfileResolver: () => throw ArgumentError('bad host'),
    );

    final result = await locator<PayjoinLifecycle>().resume();

    expect(
      result,
      isA<Err<void, PayjoinFailure>>().having(
        (value) => value.failure,
        'failure',
        isA<PayjoinUnexpectedFailure>().having(
          (failure) => failure.logMessage,
          'logMessage',
          contains('storage unavailable'),
        ),
      ),
    );
    await locator<PayjoinLifecycle>().dispose();
  });

  test('sync reads no reservation while Payjoin storage cannot open', () async {
    final locator = GetIt.asNewInstance();
    _registerSettings(locator);
    addTearDown(locator.reset);
    locator.registerLazySingleton<RuntimeAdmission>(
      () => throw StateError('storage unavailable'),
    );
    locator.registerLazySingleton<Secrets>(
      () => throw StateError('storage unavailable'),
    );
    mountPayjoin(locator, startRecovery: false);

    final result = await locator<InputReservationPort>().reservations();

    expect(result, isA<Err<List<InputReservation>, SyncFailure>>());
    // Unflattened by the sync port, the same read names its cause: the
    // runtime it reached could not open its storage, instead of failing on a
    // locator entry this test never registered.
    expect(
      (await locator<Payjoin>().sessions.inputReservations()
              as Err<List<PayjoinInputReservation>, PayjoinFailure>)
          .failure,
      isA<PayjoinUnexpectedFailure>().having(
        (failure) => failure.logMessage,
        'logMessage',
        contains('storage unavailable'),
      ),
    );
    await locator<PayjoinLifecycle>().dispose();
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:silent/setup.dart';
import 'package:silent/silent.dart';
import 'package:silent/src/domain/usecases/revoke_sp_wallet_usecase.dart';

class _Preferences extends Mock implements Preferences {}

class _Store extends Mock implements SharedPreferencesAsync {}

class _Revoke extends Mock implements RevokeSpWalletUsecase {}

void main() {
  late _Preferences preferences;
  late _Store store;
  late _Revoke revoke;
  const key = 'silent.experimental.enabled';

  setUp(() {
    preferences = _Preferences();
    store = _Store();
    revoke = _Revoke();
    when(preferences.watchDeveloperEnvironment)
        .thenAnswer((_) => const Stream.empty());
  });

  Future<SilentExperimental> open({
    Environment network = Environment.testnet,
    bool superuser = true,
    bool experimental = true,
    Future<bool> Function()? hasExistingWallet,
  }) async {
    when(preferences.readDeveloperEnvironment).thenAnswer(
      (_) async => Ok((
        environment: network,
        isSuperuser: superuser,
        isDevModeEnabled: experimental,
      )),
    );
    final owner = await SilentExperimental.open(
      preferences,
      revoke: revoke,
      store: store,
      hasExistingWallet: hasExistingWallet,
    );
    addTearDown(owner.close);
    return owner;
  }

  for (final network in [
    Environment.mainnet,
    Environment.testnet,
    Environment.regtest,
  ]) {
    for (final superuser in [false, true]) {
      for (final experimental in [false, true]) {
        for (final enabled in [false, true]) {
          test(
            '$network superuser=$superuser experimental=$experimental enabled=$enabled',
            () async {
              when(() => store.getBool(key)).thenAnswer((_) async => enabled);
              var probedWallet = false;
              final owner = await open(
                network: network,
                superuser: superuser,
                experimental: experimental,
                hasExistingWallet: () async {
                  probedWallet = true;
                  return true;
                },
              );
              final visible =
                  network != Environment.regtest && superuser && experimental;
              expect(owner.showSwitch, visible);
              expect(owner.effective.value, visible && enabled);
              expect(probedWallet, false);
              verifyNever(() => store.setBool(key, any()));
            },
          );
        }
      }
    }
  }

  test('absent preference defaults to off when no SP wallet exists', () async {
    when(() => store.getBool(key)).thenAnswer((_) async => null);
    final withoutProbe = await open();
    expect(withoutProbe.showSwitch, true);
    expect(withoutProbe.enabled, false);
    expect(withoutProbe.effective.value, false);

    final withNegativeProbe = await open(hasExistingWallet: () async => false);
    expect(withNegativeProbe.showSwitch, true);
    expect(withNegativeProbe.enabled, false);
    expect(withNegativeProbe.effective.value, false);
    verifyNever(() => store.setBool(key, any()));
    verifyNever(revoke.execute);
  });

  test(
    'absent preference defaults to on when an SP wallet already exists',
    () async {
      when(() => store.getBool(key)).thenAnswer((_) async => null);
      final owner = await open(hasExistingWallet: () async => true);
      expect(owner.showSwitch, true);
      expect(owner.enabled, true);
      expect(owner.effective.value, true);
      verifyNever(() => store.setBool(key, any()));
      verifyNever(revoke.execute);
    },
  );

  test(
    'unreadable existing-wallet probe fails closed when preference is absent',
    () async {
      when(() => store.getBool(key)).thenAnswer((_) async => null);
      final owner = await open(
        hasExistingWallet: () async => throw Exception('Probe failed'),
      );
      expect(owner.enabled, isNull);
      expect(owner.effective.value, false);
      verifyNever(() => store.setBool(key, any()));
      verifyNever(revoke.execute);
    },
  );

  test('enabling from off persists true without revoking', () async {
    when(() => store.getBool(key)).thenAnswer((_) async => null);
    when(() => store.setBool(key, true)).thenAnswer((_) async {});
    final owner = await open(hasExistingWallet: () async => false);
    expect(owner.enabled, false);
    expect(owner.effective.value, false);

    expect(await owner.setEnabled(true), isA<Ok<void, SilentFailure>>());
    expect(owner.enabled, true);
    expect(owner.effective.value, true);
    verify(() => store.setBool(key, true)).called(1);
    verifyNever(revoke.execute);
  });

  test(
    'revoke failure preserves the enabled preference and admits retry',
    () async {
      when(() => store.getBool(key)).thenAnswer((_) async => null);
      final owner = await open(hasExistingWallet: () async => true);
      const failure = SilentUnexpected('fixture');
      when(revoke.execute).thenAnswer((_) async {
        expect(owner.effective.value, false);
        return const Err(failure);
      });
      expect(
        await owner.setEnabled(false),
        isA<Err<void, SilentFailure>>().having(
          (err) => err.failure,
          'failure',
          same(failure),
        ),
      );
      expect(owner.enabled, true);
      expect(owner.effective.value, true);
      verifyNever(() => store.setBool(key, any()));

      when(revoke.execute).thenAnswer((_) async => const Ok(null));
      when(() => store.setBool(key, false)).thenAnswer((_) async {});
      expect(await owner.setEnabled(false), isA<Ok>());
      expect(owner.effective.value, false);
      verifyInOrder([revoke.execute, () => store.setBool(key, false)]);
    },
  );

  test('successful revoke followed by failed persistence keeps the saved switch on', () async {
    when(() => store.getBool(key)).thenAnswer((_) async => true);
    when(revoke.execute).thenAnswer((_) async => const Ok(null));
    when(() => store.setBool(key, false))
        .thenThrow(Exception('Unwritable fixture'));
    final owner = await open();
    expect(await owner.setEnabled(false), isA<Err<void, SilentFailure>>());
    verifyInOrder([revoke.execute, () => store.setBool(key, false)]);
    expect(owner.enabled, true);
    expect(owner.effective.value, true);
    expect(owner.busy, false);
  });

  test('unreadable preference is not an absent preference', () async {
    when(() => store.getBool(key)).thenThrow(Exception('Unreadable fixture'));
    var probedWallet = false;
    final owner = await open(
      hasExistingWallet: () async {
        probedWallet = true;
        return true;
      },
    );
    expect(owner.enabled, isNull);
    expect(owner.effective.value, false);
    expect(probedWallet, false);
    verifyNever(() => store.setBool(key, any()));
    verifyNever(revoke.execute);
  });
}

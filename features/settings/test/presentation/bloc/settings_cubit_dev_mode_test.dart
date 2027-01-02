import 'package:settings/testing.dart';

import 'dart:async';

import 'package:preferences/preferences.dart';
import 'package:bull_ark/bull_ark.dart' show ArkFeatureStorageFailure;
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:primitives/primitives.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockGetSettingsUsecase extends Mock implements Preferences {}

class _MockSetEnvironmentUsecase extends Mock
    implements SetEnvironmentUsecase {}

class _MockSetBitcoinUnitUsecase extends Mock
    implements SetBitcoinUnitUsecase {}

class _MockSetLanguageUsecase extends Mock implements SetLanguageUsecase {}

class _MockSetCurrencyUsecase extends Mock implements SetCurrencyUsecase {}

class _MockSyncExchangeCurrencyUsecase extends Mock
    implements SyncExchangeCurrencyUsecase {}

class _MockSetHideAmountsUsecase extends Mock
    implements SetHideAmountsUsecase {}

class _MockSetIsSuperuserUsecase extends Mock
    implements SetIsSuperuserUsecase {}

class _MockSetIsDevModeUsecase extends Mock implements SetIsDevModeUsecase {}

class _MockSetThemeModeUsecase extends Mock implements SetThemeModeUsecase {}

class _MockSetScreenCaptureProtectionUsecase extends Mock
    implements SetScreenCaptureProtectionUsecase {}

class _MockSetShowPaymentAnimationsUsecase extends Mock
    implements SetShowPaymentAnimationsUsecase {}

class _MockSetPayjoinEnabledUsecase extends Mock
    implements SetPayjoinEnabledUsecase {}

class _MockWatchPayjoinPolicyUsecase extends Mock
    implements WatchPayjoinPolicyUsecase {}

class _MockSetPayjoinMinAmountUsecase extends Mock
    implements SetPayjoinMinAmountUsecase {}

class _MockSetPayjoinExpireAfterSecUsecase extends Mock
    implements SetPayjoinExpireAfterSecUsecase {}

class _MockRevokeSpWalletUsecase extends Mock
    implements RevokeSpWalletForSettingsUsecase {}

class _MockCheckSpWalletSetupUsecase extends Mock
    implements CheckSpWalletSetupForSettingsUsecase {}

class _MockSetErrorReportingUsecase extends Mock
    implements SetErrorReportingUsecase {}

class _MockSetExchangeTestnetBasicAuthUsecase extends Mock
    implements SetExchangeTestnetBasicAuthUsecase {}

class _MockLoadExchangeTestnetBasicAuthUsecase extends Mock
    implements LoadExchangeTestnetBasicAuthUsecase {}

class _MockSetRegtestBasicAuthUsecase extends Mock
    implements SetRegtestBasicAuthUsecase {}

class _MockLoadRegtestBasicAuthUsecase extends Mock
    implements LoadRegtestBasicAuthUsecase {}

LoadRegtestBasicAuthUsecase _loadRegtestBasicAuth() {
  final usecase = _MockLoadRegtestBasicAuthUsecase();
  when(usecase.execute)
      .thenAnswer((_) async => const Ok((username: null, password: null)));
  return usecase;
}

LoadExchangeTestnetBasicAuthUsecase _loadBasicAuth() {
  final usecase = _MockLoadExchangeTestnetBasicAuthUsecase();
  when(usecase.execute)
      .thenAnswer((_) async => const Ok((username: null, password: null)));
  return usecase;
}

SettingsEntity _settings({bool isDevModeEnabled = true}) => SettingsEntity(
  environment: Environment.mainnet,
  bitcoinUnit: BitcoinUnit.sats,
  currencyCode: 'USD',
  isSuperuser: true,
  isDevModeEnabled: isDevModeEnabled,
);

class _SetAmountMode extends Mock implements SetAmountInputModeUsecase {}

void main() {
  late _MockSetIsSuperuserUsecase setIsSuperuserUsecase;
  late _MockSetIsDevModeUsecase setIsDevModeUsecase;
  late _MockRevokeSpWalletUsecase revokeSpWalletUsecase;
  late int arkExperimentalWrites;
  late _MockCheckSpWalletSetupUsecase checkSpWalletSetupUsecase;
  late SettingsCubit cubit;
  late _SetAmountMode setAmountMode;
  late _MockSetCurrencyUsecase setCurrency;
  late _MockSyncExchangeCurrencyUsecase syncCurrency;

  setUp(() {
    setAmountMode = _SetAmountMode();
    setCurrency = _MockSetCurrencyUsecase();
    syncCurrency = _MockSyncExchangeCurrencyUsecase();
    setIsSuperuserUsecase = _MockSetIsSuperuserUsecase();
    setIsDevModeUsecase = _MockSetIsDevModeUsecase();
    revokeSpWalletUsecase = _MockRevokeSpWalletUsecase();
    arkExperimentalWrites = 0;
    checkSpWalletSetupUsecase = _MockCheckSpWalletSetupUsecase();

    when(() => setIsDevModeUsecase.execute(any()))
        .thenAnswer((_) async => const Ok(null));
    when(() => setIsSuperuserUsecase.execute(false))
        .thenAnswer((_) async => const Ok(null));
    when(() => revokeSpWalletUsecase.execute())
        .thenAnswer((_) async => const Ok(null));
    when(() => checkSpWalletSetupUsecase.execute())
        .thenAnswer((_) async => Ok(false));

    final watchPayjoinPolicyUsecase = _MockWatchPayjoinPolicyUsecase();
    when(() => watchPayjoinPolicyUsecase.execute())
        .thenAnswer((_) => const Stream<PayjoinPolicy>.empty());

    cubit = SettingsCubit(
      loadPreferencesUsecase: LoadSettingsUsecase(_MockGetSettingsUsecase()),
      setEnvironmentUsecase: _MockSetEnvironmentUsecase(),
      setBitcoinUnitUsecase: _MockSetBitcoinUnitUsecase(),
      setAmountInputModeUsecase: setAmountMode,
      setLanguageUsecase: _MockSetLanguageUsecase(),
      setCurrencyUsecase: setCurrency,
      syncExchangeCurrencyUsecase: syncCurrency,
      setHideAmountsUsecase: _MockSetHideAmountsUsecase(),
      setIsSuperuserUsecase: setIsSuperuserUsecase,
      setIsDevModeUsecase: setIsDevModeUsecase,
      setThemeModeUsecase: _MockSetThemeModeUsecase(),
      revokeSpWalletUsecase: revokeSpWalletUsecase,
      setArkExperimentalUsecase: SetArkExperimentalUsecase((enabled) async {
        expect(enabled, false);
        arkExperimentalWrites++;
        return const Err(ArkFeatureStorageFailure());
      }),
      checkSpWalletSetupUsecase: checkSpWalletSetupUsecase,
      setErrorReportingUsecase: _MockSetErrorReportingUsecase(),
      setScreenCaptureProtectionUsecase:
          _MockSetScreenCaptureProtectionUsecase(),
      loadExchangeTestnetBasicAuthUsecase: _loadBasicAuth(),
      loadRegtestBasicAuthUsecase: _loadRegtestBasicAuth(),
      setRegtestBasicAuthUsecase: _MockSetRegtestBasicAuthUsecase(),
      setShowPaymentAnimationsUsecase: _MockSetShowPaymentAnimationsUsecase(),
      setExchangeTestnetBasicAuthUsecase:
          _MockSetExchangeTestnetBasicAuthUsecase(),
      setPayjoinEnabledUsecase: _MockSetPayjoinEnabledUsecase(),
      watchPayjoinPolicyUsecase: watchPayjoinPolicyUsecase,
      setPayjoinMinAmountUsecase: _MockSetPayjoinMinAmountUsecase(),
      setPayjoinExpireAfterSecUsecase: _MockSetPayjoinExpireAfterSecUsecase(),
    );
  });

  tearDown(() => cubit.close());

  test('Silent opt-out uses one owner command and refreshes setup even if saving fails', () async {
    const failure = SettingsStorageFailure('Opt-out write failed');
    cubit.emit(
      cubit.state.copyWith(storedSettings: _settings(), isSpWalletSetup: true),
    );
    when(() => revokeSpWalletUsecase.setExperimental(false))
        .thenAnswer((_) async => const Err(failure));
    await cubit.setSilentExperimental(false);
    expect(cubit.state.failure, same(failure));
    expect(cubit.state.isSpWalletSetup, false);
    expect(cubit.state.isDevModeEnabled, true);
    verifyInOrder([
      () => revokeSpWalletUsecase.setExperimental(false),
      checkSpWalletSetupUsecase.execute,
    ]);
    verifyNever(revokeSpWalletUsecase.execute);
  });

  test(
    'Ark write failure stays in Settings state without revoking SP',
    () async {
      cubit.emit(cubit.state.copyWith(storedSettings: _settings()));
      await cubit.setArkExperimental(false);
      expect(cubit.state.failure, isA<SettingsStorageFailure>());
      expect(arkExperimentalWrites, 1);
      verifyZeroInteractions(revokeSpWalletUsecase);
    },
  );

  test('currency completion preserves the persisted input mode and Undo preserves currency', () async {
    cubit.emit(cubit.state.copyWith(storedSettings: _settings()));
    final currency = Completer<Result<void, SettingsFailure>>();
    when(() => setCurrency.execute('CAD')).thenAnswer((_) => currency.future);
    when(() => syncCurrency.execute('CAD'))
        .thenAnswer((_) async => const Ok(null));
    when(() => setAmountMode.execute(fiat: true))
        .thenAnswer((_) async => const Ok(null));
    when(() => setAmountMode.execute(fiat: false))
        .thenAnswer((_) async => const Ok(null));
    final changingCurrency = cubit.changeCurrency('CAD');
    await cubit.setStartAmountsInFiat(true);
    currency.complete(const Ok(null));
    await changingCurrency;
    expect(cubit.state.storedSettings?.startAmountsInFiat, isTrue);
    expect(cubit.state.currencyCode, 'CAD');
    await cubit.setStartAmountsInFiat(false);
    expect(cubit.state.storedSettings?.startAmountsInFiat, isFalse);
    expect(cubit.state.currencyCode, 'CAD');
  });

  test('input mode completion preserves a newer currency', () async {
    cubit.emit(cubit.state.copyWith(storedSettings: _settings()));
    final mode = Completer<Result<void, SettingsFailure>>();
    when(() => setAmountMode.execute(fiat: true))
        .thenAnswer((_) => mode.future);
    when(() => setCurrency.execute('CAD'))
        .thenAnswer((_) async => const Ok(null));
    when(() => syncCurrency.execute('CAD'))
        .thenAnswer((_) async => const Ok(null));
    final changingMode = cubit.setStartAmountsInFiat(true);
    await cubit.changeCurrency('CAD');
    mode.complete(const Ok(null));
    await changingMode;
    expect(cubit.state.currencyCode, 'CAD');
    expect(cubit.state.storedSettings?.startAmountsInFiat, isTrue);
  });

  test('a failed input mode write keeps the stored preference', () async {
    cubit.emit(cubit.state.copyWith(storedSettings: _settings()));
    when(() => setAmountMode.execute(fiat: true))
        .thenAnswer((_) async => const Err(SettingsStorageFailure()));
    await cubit.setStartAmountsInFiat(true);
    expect(cubit.state.storedSettings?.startAmountsInFiat, isFalse);
    expect(cubit.state.failure, isA<SettingsStorageFailure>());
  });

  group('toggleSuperuserMode', () {
    for (final environment in [Environment.testnet, Environment.regtest]) {
      test(
        'revoking Superuser presents mainnet instead of $environment',
        () async {
          cubit.emit(
            cubit.state.copyWith(
              storedSettings: _settings().copyWith(environment: environment),
            ),
          );

          await cubit.toggleSuperuserMode(false);

          expect(cubit.state.isSuperuser, isFalse);
          expect(cubit.state.environment, Environment.mainnet);
          expect(cubit.state.isDevModeEnabled, isFalse);
          verify(() => setIsSuperuserUsecase.execute(false)).called(1);
        },
      );
    }

    test(
      'revoking Superuser on mainnet leaves Experimental unchanged',
      () async {
        cubit.emit(cubit.state.copyWith(storedSettings: _settings()));

        await cubit.toggleSuperuserMode(false);

        expect(cubit.state.isSuperuser, isFalse);
        expect(cubit.state.environment, Environment.mainnet);
        expect(cubit.state.isDevModeEnabled, isTrue);
      },
    );
  });

  group('toggleDevMode', () {
    test(
      'disabling developer mode publishes the committed mainnet selection',
      () async {
        cubit.emit(
          cubit.state.copyWith(
            storedSettings: _settings().copyWith(
              environment: Environment.testnet,
            ),
          ),
        );
        await cubit.toggleDevMode(false);
        expect(cubit.state.environment, Environment.mainnet);
        expect(cubit.state.storedSettings?.isDevModeEnabled, isFalse);
        verify(() => setIsDevModeUsecase.execute(false)).called(1);
      },
    );

    test(
      'dev-mode true -> false revokes the SP wallet; the wallet feature picks '
      'the change up from SilentSetupChanged, settings never drives it',
      () async {
        // Seed cubit state with dev mode currently enabled.
        cubit.emit(
          cubit.state.copyWith(
            storedSettings: _settings(isDevModeEnabled: true),
          ),
        );

        await cubit.toggleDevMode(false);

        verify(() => revokeSpWalletUsecase.execute()).called(1);
        verify(() => setIsDevModeUsecase.execute(false)).called(1);
        expect(cubit.state.storedSettings?.isDevModeEnabled, false);
      },
    );

    test(
      'dev-mode false -> true does NOT call RevokeSpWalletUsecase',
      () async {
        cubit.emit(
          cubit.state.copyWith(
            storedSettings: _settings(isDevModeEnabled: false),
          ),
        );

        await cubit.toggleDevMode(true);

        verifyNever(() => revokeSpWalletUsecase.execute());
        verify(() => setIsDevModeUsecase.execute(true)).called(1);
        expect(cubit.state.storedSettings?.isDevModeEnabled, true);
      },
    );

    test(
      'dev-mode toggle-off keeps dev mode enabled when revoke fails',
      () async {
        when(() => revokeSpWalletUsecase.execute()).thenAnswer(
          (_) async => const Err(SettingsStorageFailure('file locked')),
        );
        cubit.emit(
          cubit.state.copyWith(
            storedSettings: _settings(isDevModeEnabled: true),
          ),
        );

        await cubit.toggleDevMode(false);

        verify(() => revokeSpWalletUsecase.execute()).called(1);
        verifyNever(() => setIsDevModeUsecase.execute(false));
        expect(cubit.state.storedSettings?.isDevModeEnabled, true);
        expect(cubit.state.revokeSpFailed, isTrue);
      },
    );

    test('a failed dev-mode write after a successful revoke still re-reads the '
        'SP setup flag', () async {
      when(() => setIsDevModeUsecase.execute(any())).thenAnswer(
        (_) async => const Err(SettingsStorageFailure('write failed')),
      );
      cubit.emit(
        cubit.state.copyWith(
          storedSettings: _settings(isDevModeEnabled: true),
          isSpWalletSetup: true,
        ),
      );

      await cubit.toggleDevMode(false);

      // The revoke already dropped the wallet, so the flag must not keep
      // claiming it is set up just because the dev-mode write failed.
      verify(() => revokeSpWalletUsecase.execute()).called(1);
      verify(() => checkSpWalletSetupUsecase.execute()).called(1);
      expect(cubit.state.isSpWalletSetup, isFalse);
      expect(cubit.state.failure, isA<SettingsStorageFailure>());
      expect(cubit.state.storedSettings?.isDevModeEnabled, true);
    });

    test(
      'successful toggle-off clears any previously-set revokeSpFailed',
      () async {
        // Seed state with a stale failure flag from a previous attempt.
        cubit.emit(
          cubit.state.copyWith(
            storedSettings: _settings(isDevModeEnabled: true),
            revokeSpFailed: true,
          ),
        );

        await cubit.toggleDevMode(false);

        verify(() => revokeSpWalletUsecase.execute()).called(1);
        expect(cubit.state.storedSettings?.isDevModeEnabled, false);
        expect(cubit.state.revokeSpFailed, isFalse);
      },
    );
  });
}

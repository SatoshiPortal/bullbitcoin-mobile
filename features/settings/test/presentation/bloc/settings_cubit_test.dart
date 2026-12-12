import 'package:settings/testing.dart';

import 'dart:async';

import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:screen_privacy/screen_privacy.dart';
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

class _MockRevokeSpWalletForSettingsUsecase extends Mock
    implements RevokeSpWalletForSettingsUsecase {}

class _MockCheckSpWalletSetupForSettingsUsecase extends Mock
    implements CheckSpWalletSetupForSettingsUsecase {}

class _MockSetErrorReportingUsecase extends Mock
    implements SetErrorReportingUsecase {}

class _MockSetScreenCaptureProtectionUsecase extends Mock
    implements SetScreenCaptureProtectionUsecase {}

class _MockSetShowPaymentAnimationsUsecase extends Mock
    implements SetShowPaymentAnimationsUsecase {}

class _MockSetExchangeTestnetBasicAuthUsecase extends Mock
    implements SetExchangeTestnetBasicAuthUsecase {}

class _MockLoadExchangeTestnetBasicAuthUsecase extends Mock
    implements LoadExchangeTestnetBasicAuthUsecase {}

LoadExchangeTestnetBasicAuthUsecase _loadBasicAuth() {
  final usecase = _MockLoadExchangeTestnetBasicAuthUsecase();
  when(usecase.execute)
      .thenAnswer((_) async => const Ok((username: null, password: null)));
  return usecase;
}

class _MockSetPayjoinEnabledUsecase extends Mock
    implements SetPayjoinEnabledUsecase {}

class _MockSetPayjoinMinAmountUsecase extends Mock
    implements SetPayjoinMinAmountUsecase {}

class _MockSetPayjoinExpireAfterSecUsecase extends Mock
    implements SetPayjoinExpireAfterSecUsecase {}

class _MockWatchPayjoinPolicyUsecase extends Mock
    implements WatchPayjoinPolicyUsecase {}

class _SetAmountMode extends Mock implements SetAmountInputModeUsecase {}

class _TestSettingsCubit extends SettingsCubit {
  _TestSettingsCubit({
    required super.loadPreferencesUsecase,
    required super.setEnvironmentUsecase,
    required super.setBitcoinUnitUsecase,
    required super.setAmountInputModeUsecase,
    required super.setLanguageUsecase,
    required super.setCurrencyUsecase,
    required super.syncExchangeCurrencyUsecase,
    required super.setHideAmountsUsecase,
    required super.setIsSuperuserUsecase,
    required super.setIsDevModeUsecase,
    required super.setThemeModeUsecase,
    required super.revokeSpWalletUsecase,
    required super.checkSpWalletSetupUsecase,
    required super.setErrorReportingUsecase,
    required super.setScreenCaptureProtectionUsecase,
    required super.loadExchangeTestnetBasicAuthUsecase,
    required super.setShowPaymentAnimationsUsecase,
    required super.setExchangeTestnetBasicAuthUsecase,
    required super.setPayjoinEnabledUsecase,
    required super.watchPayjoinPolicyUsecase,
    required super.setPayjoinMinAmountUsecase,
    required super.setPayjoinExpireAfterSecUsecase,
  });

  void seed(SettingsEntity settings, PayjoinPolicy policy) {
    emit(SettingsState(storedSettings: settings, payjoinPolicy: policy));
  }
}

void main() {
  setUpAll(() => registerFallbackValue(BitcoinUnit.btc));

  late StreamController<PayjoinPolicy> changes;
  late _MockSetPayjoinEnabledUsecase setPayjoinEnabled;
  late _MockSetBitcoinUnitUsecase setBitcoinUnit;
  late _MockSetScreenCaptureProtectionUsecase setScreenCapture;
  late _MockSetExchangeTestnetBasicAuthUsecase setBasicAuth;
  late _MockSetShowPaymentAnimationsUsecase setShowPaymentAnimations;
  late _MockSetIsSuperuserUsecase setSuperuser;
  late _TestSettingsCubit cubit;

  setUp(() {
    changes = StreamController<PayjoinPolicy>.broadcast();
    setPayjoinEnabled = _MockSetPayjoinEnabledUsecase();
    setBitcoinUnit = _MockSetBitcoinUnitUsecase();
    setScreenCapture = _MockSetScreenCaptureProtectionUsecase();
    setBasicAuth = _MockSetExchangeTestnetBasicAuthUsecase();
    setShowPaymentAnimations = _MockSetShowPaymentAnimationsUsecase();
    setSuperuser = _MockSetIsSuperuserUsecase();
    final watchChanges = _MockWatchPayjoinPolicyUsecase();
    when(() => watchChanges.execute()).thenAnswer((_) => changes.stream);
    cubit = _TestSettingsCubit(
      loadPreferencesUsecase: LoadSettingsUsecase(_MockGetSettingsUsecase()),
      setEnvironmentUsecase: _MockSetEnvironmentUsecase(),
      setAmountInputModeUsecase: _SetAmountMode(),
      setBitcoinUnitUsecase: setBitcoinUnit,
      setLanguageUsecase: _MockSetLanguageUsecase(),
      setCurrencyUsecase: _MockSetCurrencyUsecase(),
      syncExchangeCurrencyUsecase: _MockSyncExchangeCurrencyUsecase(),
      setHideAmountsUsecase: _MockSetHideAmountsUsecase(),
      setIsSuperuserUsecase: setSuperuser,
      setIsDevModeUsecase: _MockSetIsDevModeUsecase(),
      setThemeModeUsecase: _MockSetThemeModeUsecase(),
      revokeSpWalletUsecase: _MockRevokeSpWalletForSettingsUsecase(),
      checkSpWalletSetupUsecase: _MockCheckSpWalletSetupForSettingsUsecase(),
      setErrorReportingUsecase: _MockSetErrorReportingUsecase(),
      setScreenCaptureProtectionUsecase: setScreenCapture,
      loadExchangeTestnetBasicAuthUsecase: _loadBasicAuth(),
      setShowPaymentAnimationsUsecase: setShowPaymentAnimations,
      setExchangeTestnetBasicAuthUsecase: setBasicAuth,
      setPayjoinEnabledUsecase: setPayjoinEnabled,
      watchPayjoinPolicyUsecase: watchChanges,
      setPayjoinMinAmountUsecase: _MockSetPayjoinMinAmountUsecase(),
      setPayjoinExpireAfterSecUsecase: _MockSetPayjoinExpireAfterSecUsecase(),
    );
    cubit.seed(
      const SettingsEntity(
        environment: Environment.mainnet,
        bitcoinUnit: BitcoinUnit.sats,
        currencyCode: 'USD',
      ),
      PayjoinPolicy.defaults().copyWith(receiveEnabled: true),
    );
  });

  tearDown(() async {
    await cubit.close();
    await changes.close();
  });

  group('Exchange testnet Basic Auth', () {
    test(
      'is stored through Exchange and kept out of the stored settings',
      () async {
        when(
          () => setBasicAuth.execute(
            username: any(named: 'username'),
            password: any(named: 'password'),
          ),
        ).thenAnswer((_) async => const Ok(null));
        final settings = cubit.state.storedSettings;

        await cubit.setExchangeTestnetBasicAuth(
          username: ' user ',
          password: '   ',
        );

        verify(() => setBasicAuth.execute(username: 'user', password: null))
            .called(1);
        expect(cubit.state.exchangeTestnetBasicAuthUsername, 'user');
        expect(cubit.state.exchangeTestnetBasicAuthPassword, isNull);
        expect(cubit.state.storedSettings, settings);
      },
    );

    test('a refused write leaves the displayed credential alone', () async {
      when(
        () => setBasicAuth.execute(
          username: any(named: 'username'),
          password: any(named: 'password'),
        ),
      ).thenAnswer(
        (_) async => const Err(SettingsStorageFailure('store refused')),
      );

      await cubit.setExchangeTestnetBasicAuth(username: 'user');

      expect(cubit.state.exchangeTestnetBasicAuthUsername, isNull);
      expect(cubit.state.failure, isA<SettingsStorageFailure>());
    });
  });

  test(
    'withdrawing superuser disables developer mode and keeps later settings',
    () async {
      final completion = Completer<Result<void, SettingsFailure>>();
      when(() => setSuperuser.execute(false))
          .thenAnswer((_) => completion.future);
      cubit.seed(
        const SettingsEntity(
          environment: Environment.testnet,
          bitcoinUnit: BitcoinUnit.sats,
          currencyCode: 'USD',
          isSuperuser: true,
          isDevModeEnabled: true,
        ),
        PayjoinPolicy.defaults(),
      );
      final withdrawing = cubit.toggleSuperuserMode(false);
      cubit.seed(
        const SettingsEntity(
          environment: Environment.testnet,
          bitcoinUnit: BitcoinUnit.btc,
          currencyCode: 'CAD',
          isSuperuser: true,
          isDevModeEnabled: true,
        ),
        PayjoinPolicy.defaults(),
      );
      completion.complete(const Ok(null));
      await withdrawing;
      expect(cubit.state.storedSettings?.environment, Environment.mainnet);
      expect(cubit.state.storedSettings?.isSuperuser, isFalse);
      expect(cubit.state.storedSettings?.isDevModeEnabled, isFalse);
      expect(cubit.state.storedSettings?.currencyCode, 'CAD');
      expect(cubit.state.storedSettings?.bitcoinUnit, BitcoinUnit.btc);
    },
  );

  test(
    'failed withdrawal and successful enable preserve the displayed network',
    () async {
      const settings = SettingsEntity(
        environment: Environment.testnet,
        bitcoinUnit: BitcoinUnit.sats,
        currencyCode: 'USD',
        isSuperuser: true,
        isDevModeEnabled: true,
      );
      cubit.seed(settings, PayjoinPolicy.defaults());
      when(() => setSuperuser.execute(false)).thenAnswer(
        (_) async => const Err(SettingsStorageFailure('write refused')),
      );
      await cubit.toggleSuperuserMode(false);
      expect(cubit.state.storedSettings, settings);
      expect(cubit.state.failure, isA<SettingsStorageFailure>());
      cubit.seed(
        settings.copyWith(isSuperuser: false),
        PayjoinPolicy.defaults(),
      );
      when(() => setSuperuser.execute(true))
          .thenAnswer((_) async => const Ok(null));
      await cubit.toggleSuperuserMode(true);
      expect(cubit.state.storedSettings?.isSuperuser, isTrue);
      expect(cubit.state.storedSettings?.environment, Environment.testnet);
      expect(cubit.state.storedSettings?.isDevModeEnabled, isTrue);
    },
  );

  test('a successful disable updates the cubit state to false', () async {
    when(
      () => setPayjoinEnabled.execute(
        PayjoinAction.receive,
        false,
        requestConsent: any(named: 'requestConsent'),
      ),
    ).thenAnswer((_) async => const Ok<bool, SettingsFailure>(false));

    await cubit.togglePayjoinEnabled(
      PayjoinAction.receive,
      false,
      requestConsent: () async => true,
    );

    expect(cubit.state.isPayjoinEnabled(PayjoinAction.receive), isFalse);
  });

  test('external persisted changes keep the cubit in sync', () async {
    changes.add(PayjoinPolicy.defaults());
    await Future<void>.delayed(Duration.zero);

    expect(cubit.state.isPayjoinEnabled(PayjoinAction.receive), isFalse);
  });

  group('a write that does not stick', () {
    // The toggles used to emit optimistically: the switch moved on screen
    // while storage kept the old value, which silently reverted on the next
    // launch.
    test('leaves the displayed value alone and reports the failure', () async {
      when(() => setBitcoinUnit.execute(any())).thenAnswer(
        (_) async => const Err(SettingsStorageFailure('drift write failed')),
      );

      await cubit.toggleSatsUnit(false);

      expect(
        cubit.state.storedSettings?.bitcoinUnit,
        BitcoinUnit.sats,
        reason: 'the toggle must not claim a value storage never took',
      );
      expect(cubit.state.failure, isA<SettingsStorageFailure>());
    });

    test('a successful write does move the displayed value', () async {
      when(() => setBitcoinUnit.execute(any()))
          .thenAnswer((_) async => const Ok(null));

      await cubit.toggleSatsUnit(false);

      expect(cubit.state.storedSettings?.bitcoinUnit, BitcoinUnit.btc);
      expect(cubit.state.failure, isNull);
    });

    // `init` mirrors the persisted value into this flag, so it must never get
    // ahead of storage. Opting out is the dangerous direction — it would lower
    // FLAG_SECURE while storage still says protection is on.
    test(
      'screen-capture protection is not lowered on a failed write',
      () async {
        ScreenCaptureProtection.instance.enabledByUser = true;
        when(() => setScreenCapture.execute(any())).thenAnswer(
          (_) async => const Err(SettingsStorageFailure('drift write failed')),
        );

        await cubit.toggleScreenCaptureProtection(false);

        expect(ScreenCaptureProtection.instance.enabledByUser, isTrue);
        expect(
          cubit.state.storedSettings?.screenCaptureProtectionEnabled,
          isTrue,
          reason:
              'the switch must snap back to the value storage actually holds',
        );
        expect(cubit.state.failure, isA<SettingsStorageFailure>());
      },
    );

    // The opposite direction: enabling that did not persist must not look
    // protected, or the user believes they are covered and is not after a
    // restart.
    test('screen-capture protection is not raised on a failed write', () async {
      ScreenCaptureProtection.instance.enabledByUser = false;
      when(() => setScreenCapture.execute(any())).thenAnswer(
        (_) async => const Err(SettingsStorageFailure('drift write failed')),
      );

      await cubit.toggleScreenCaptureProtection(true);

      expect(ScreenCaptureProtection.instance.enabledByUser, isFalse);
      expect(cubit.state.failure, isA<SettingsStorageFailure>());
    });

    test('payment animations toggle persists and updates the state', () async {
      when(() => setShowPaymentAnimations.execute(any()))
          .thenAnswer((_) async => const Ok(null));

      await cubit.toggleShowPaymentAnimations(false);

      verify(() => setShowPaymentAnimations.execute(false)).called(1);
      expect(cubit.state.storedSettings?.showPaymentAnimations, isFalse);
      expect(cubit.state.showPaymentAnimations, isFalse);
      expect(cubit.state.failure, isNull);
    });

    test(
      'payment animations toggle keeps the stored value on a failed write',
      () async {
        when(() => setShowPaymentAnimations.execute(any())).thenAnswer(
          (_) async => const Err(SettingsStorageFailure('drift write failed')),
        );

        await cubit.toggleShowPaymentAnimations(false);

        expect(cubit.state.showPaymentAnimations, isTrue);
        expect(cubit.state.failure, isA<SettingsStorageFailure>());
      },
    );

    test('clearFailure lets the next failure fire again', () async {
      when(() => setBitcoinUnit.execute(any())).thenAnswer(
        (_) async => const Err(SettingsStorageFailure('drift write failed')),
      );
      await cubit.toggleSatsUnit(false);
      expect(cubit.state.failure, isNotNull);

      cubit.clearFailure();

      expect(cubit.state.failure, isNull);
    });
  });
}

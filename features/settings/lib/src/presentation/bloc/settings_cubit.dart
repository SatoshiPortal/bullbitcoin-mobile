import 'package:settings/src/domain/usecases/load_settings_usecase.dart';

import 'dart:async';

import 'package:settings/src/domain/usecases/set_amount_input_mode_usecase.dart';

import 'package:preferences/preferences.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:screen_privacy/screen_privacy.dart';
import 'package:settings/src/domain/usecases/check_sp_wallet_setup_for_settings_usecase.dart';
import 'package:settings/src/domain/settings_failure.dart';
import 'package:settings/src/domain/usecases/revoke_sp_wallet_for_settings_usecase.dart';
import 'package:settings/src/domain/usecases/set_ark_experimental_usecase.dart';
import 'package:settings/src/domain/usecases/set_bitcoin_unit_usecase.dart';
import 'package:settings/src/domain/usecases/set_error_reporting_usecase.dart';
import 'package:settings/src/domain/usecases/set_currency_usecase.dart';
import 'package:settings/src/domain/usecases/set_environment_usecase.dart';
import 'package:settings/src/domain/usecases/set_hide_amounts_usecase.dart';
import 'package:settings/src/domain/usecases/set_is_dev_mode_usecase.dart';
import 'package:settings/src/domain/usecases/load_exchange_testnet_basic_auth_usecase.dart';
import 'package:settings/src/domain/usecases/load_regtest_basic_auth_usecase.dart';
import 'package:settings/src/domain/usecases/set_exchange_testnet_basic_auth_usecase.dart';
import 'package:settings/src/domain/usecases/set_regtest_basic_auth_usecase.dart';
import 'package:settings/src/domain/usecases/set_is_superuser_usecase.dart';
import 'package:settings/src/domain/usecases/set_language_usecase.dart';
import 'package:settings/src/domain/usecases/set_payjoin_enabled_usecase.dart';
import 'package:settings/src/domain/usecases/set_payjoin_expire_after_sec_usecase.dart';
import 'package:settings/src/domain/usecases/set_payjoin_min_amount_usecase.dart';
import 'package:settings/src/domain/usecases/set_screen_capture_protection_usecase.dart';
import 'package:settings/src/domain/usecases/set_show_payment_animations_usecase.dart';
import 'package:settings/src/domain/usecases/set_theme_mode_usecase.dart';
import 'package:settings/src/domain/usecases/sync_exchange_currency_usecase.dart';
import 'package:settings/src/domain/usecases/watch_payjoin_policy_usecase.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:primitives/primitives.dart'
    show BitcoinUnit, Err, Ok, Result, Sats;

part 'settings_cubit.freezed.dart';
part 'settings_state.dart';

class SettingsCubit extends Cubit<SettingsState> {
  SettingsCubit({
    required this._loadPreferencesUsecase,
    required this._setEnvironmentUsecase,
    required this._setBitcoinUnitUsecase,
    required this._setAmountInputModeUsecase,
    required this._setLanguageUsecase,
    required this._setCurrencyUsecase,
    required this._syncExchangeCurrencyUsecase,
    required this._setHideAmountsUsecase,
    required this._setIsSuperuserUsecase,
    required this._setIsDevModeUsecase,
    required this._setThemeModeUsecase,
    required this._revokeSpWalletUsecase,
    this._setArkExperimentalUsecase,
    required this._checkSpWalletSetupUsecase,
    required this._setErrorReportingUsecase,
    required this._setScreenCaptureProtectionUsecase,
    required this._loadExchangeTestnetBasicAuthUsecase,
    required this._setShowPaymentAnimationsUsecase,
    required this._setExchangeTestnetBasicAuthUsecase,
    required this._loadRegtestBasicAuthUsecase,
    required this._setRegtestBasicAuthUsecase,
    required this._setPayjoinEnabledUsecase,
    required this._watchPayjoinPolicyUsecase,
    required this._setPayjoinMinAmountUsecase,
    required this._setPayjoinExpireAfterSecUsecase,
  }) : super(const SettingsState()) {
    _payjoinPolicySubscription = _watchPayjoinPolicyUsecase.execute().listen((
      policy,
    ) {
      if (isClosed || state.payjoinPolicy == policy) return;
      emit(state.copyWith(payjoinPolicy: policy));
    });
  }

  final SetEnvironmentUsecase _setEnvironmentUsecase;
  final LoadSettingsUsecase _loadPreferencesUsecase;
  final SetBitcoinUnitUsecase _setBitcoinUnitUsecase;
  final SetAmountInputModeUsecase _setAmountInputModeUsecase;
  final SetLanguageUsecase _setLanguageUsecase;
  final SetCurrencyUsecase _setCurrencyUsecase;
  final SyncExchangeCurrencyUsecase _syncExchangeCurrencyUsecase;
  final SetHideAmountsUsecase _setHideAmountsUsecase;
  final SetIsSuperuserUsecase _setIsSuperuserUsecase;
  final SetThemeModeUsecase _setThemeModeUsecase;
  final SetIsDevModeUsecase _setIsDevModeUsecase;
  final RevokeSpWalletForSettingsUsecase _revokeSpWalletUsecase;
  final SetArkExperimentalUsecase? _setArkExperimentalUsecase;
  final CheckSpWalletSetupForSettingsUsecase _checkSpWalletSetupUsecase;
  final SetErrorReportingUsecase _setErrorReportingUsecase;
  final SetScreenCaptureProtectionUsecase _setScreenCaptureProtectionUsecase;
  final LoadExchangeTestnetBasicAuthUsecase
  _loadExchangeTestnetBasicAuthUsecase;
  final SetShowPaymentAnimationsUsecase _setShowPaymentAnimationsUsecase;
  final SetExchangeTestnetBasicAuthUsecase _setExchangeTestnetBasicAuthUsecase;
  final LoadRegtestBasicAuthUsecase _loadRegtestBasicAuthUsecase;
  final SetRegtestBasicAuthUsecase _setRegtestBasicAuthUsecase;
  final SetPayjoinEnabledUsecase _setPayjoinEnabledUsecase;
  final WatchPayjoinPolicyUsecase _watchPayjoinPolicyUsecase;
  final SetPayjoinMinAmountUsecase _setPayjoinMinAmountUsecase;
  final SetPayjoinExpireAfterSecUsecase _setPayjoinExpireAfterSecUsecase;
  late final StreamSubscription<PayjoinPolicy> _payjoinPolicySubscription;
  bool _isTogglingScreenCaptureProtection = false;

  @override
  Future<void> close() async {
    await _payjoinPolicySubscription.cancel();
    return super.close();
  }

  void clearFailure() {
    emit(state.copyWith(failure: null));
  }

  Future<void> init() async {
    final (result, basicAuth, regtestLogin, appInfo) = await (
      _loadPreferencesUsecase.execute(),
      _loadExchangeTestnetBasicAuthUsecase.execute(),
      _loadRegtestBasicAuthUsecase.execute(),
      PackageInfo.fromPlatform(),
    ).wait;
    if (isClosed) return;
    final SettingsEntity storedSettings;
    switch (result) {
      case Ok(:final value):
        storedSettings = value;
      case Err(:final failure):
        emit(state.copyWith(failure: failure));
        return;
    }
    final appVersion = '${appInfo.version}+${appInfo.buildNumber}';

    // Mirror the persisted preference into the process-wide capture controller
    // so protected screens honour the user's choice from the first frame.
    ScreenCaptureProtection.instance.enabledByUser =
        storedSettings.screenCaptureProtectionEnabled;

    // An unreadable credential is reported and left empty, never invented.
    final basicAuthValues = switch (basicAuth) {
      Ok(:final value) => value,
      Err() => null,
    };
    final regtestValues = switch (regtestLogin) {
      Ok(:final value) => value,
      Err() => null,
    };
    emit(
      state.copyWith(
        storedSettings: storedSettings,
        appVersion: appVersion,
        exchangeTestnetBasicAuthUsername: basicAuthValues?.username,
        exchangeTestnetBasicAuthPassword: basicAuthValues?.password,
        regtestBasicAuthUsername: regtestValues?.username,
        regtestBasicAuthPassword: regtestValues?.password,
        failure: switch ((basicAuth, regtestLogin)) {
          (Err(:final failure), _) || (_, Err(:final failure)) => failure,
          (Ok(), Ok()) => state.failure,
        },
      ),
    );
    await checkSpWalletSetup();
  }

  /// Refresh whether the SP wallet is set up (read through the facade). Called
  /// on init, after a dev-mode toggle, and when the wallet-settings screen is
  /// (re)entered so its SP entry reflects the current state.
  Future<void> checkSpWalletSetup() async {
    await refreshSpWalletSetup();
  }

  /// Re-checks whether the SP wallet is set up and returns the verified state,
  /// or `null` when the read failed so callers never mistake a read error for
  /// "not set up".
  Future<bool?> refreshSpWalletSetup() async {
    switch (await _checkSpWalletSetupUsecase.execute()) {
      case Ok(:final value):
        if (!isClosed) emit(state.copyWith(isSpWalletSetup: value));
        return value;
      case Err(:final failure):
        // Leave the current value alone: a failed read is not "not set up".
        log.warning(
          'SettingsCubit.checkSpWalletSetup failed: ${failure.logMessage}',
        );
        return null;
    }
  }

  Future<void> selectNetwork(Environment environment) async {
    final result = await _setEnvironmentUsecase.execute(environment);
    if (result case Err(:final failure)) {
      emit(state.copyWith(failure: failure));
      return;
    }

    emit(
      state.copyWith(
        storedSettings: state.storedSettings?.copyWith(
          environment: environment,
        ),
      ),
    );
  }

  Future<Result<void, SettingsFailure>> setBitcoinUnit(BitcoinUnit unit) async {
    log.config(
      'Bitcoin unit changed to: ${unit.name} was ${state.bitcoinUnit?.name}',
    );
    final result = await _setBitcoinUnitUsecase.execute(unit);
    if (result is Ok<void, SettingsFailure> && !isClosed) {
      emit(
        state.copyWith(
          storedSettings: state.storedSettings?.copyWith(bitcoinUnit: unit),
        ),
      );
    }
    return result;
  }

  Future<Result<void, SettingsFailure>> setStartAmountsInFiat(bool fiat) async {
    final result = await _setAmountInputModeUsecase.execute(fiat: fiat);
    if (!isClosed) {
      switch (result) {
        case Ok():
          emit(
            state.copyWith(
              storedSettings: state.storedSettings?.copyWith(
                startAmountsInFiat: fiat,
              ),
            ),
          );
        case Err(:final failure):
          emit(state.copyWith(failure: failure));
      }
    }
    return result;
  }

  Future<void> toggleSatsUnit(bool active) async {
    final result = await setBitcoinUnit(
      active ? BitcoinUnit.sats : BitcoinUnit.btc,
    );
    if (result case Err(:final failure)) {
      if (!isClosed) emit(state.copyWith(failure: failure));
    }
  }

  Future<void> changeLanguage(Language language) async {
    final settings = state.storedSettings;
    log.config(
      'Language changed to: ${language.label} was ${settings?.language?.label}',
    );
    final result = await _setLanguageUsecase.execute(language);
    if (result case Err(:final failure)) {
      emit(state.copyWith(failure: failure));
      return;
    }

    emit(
      state.copyWith(
        storedSettings: state.storedSettings?.copyWith(language: language),
      ),
    );
  }

  Future<void> changeCurrency(String currencyCode) async {
    final settings = state.storedSettings;
    log.config(
      'Currency changed to: $currencyCode was ${settings?.currencyCode}',
    );
    final result = await _setCurrencyUsecase.execute(currencyCode);
    if (result case Err(:final failure)) {
      emit(state.copyWith(failure: failure));
      return;
    }

    emit(
      state.copyWith(
        storedSettings: state.storedSettings?.copyWith(
          currencyCode: currencyCode,
        ),
      ),
    );

    final syncResult = await _syncExchangeCurrencyUsecase.execute(currencyCode);
    if (isClosed) return;
    if (syncResult case Err(:final failure)) {
      emit(state.copyWith(failure: failure));
    }
  }

  Future<void> toggleHideAmounts(bool hide) async {
    final settings = state.storedSettings;
    log.config('Hide amounts toggled: $hide was ${settings?.hideAmounts}');
    final result = await _setHideAmountsUsecase.execute(hide);
    if (result case Err(:final failure)) {
      emit(state.copyWith(failure: failure));
      return;
    }

    emit(
      state.copyWith(
        storedSettings: state.storedSettings?.copyWith(hideAmounts: hide),
      ),
    );
  }

  Future<void> toggleSuperuserMode(bool active) async {
    final settings = state.storedSettings;
    log.config('Superuser mode toggled: $active was ${settings?.isSuperuser}');
    final result = await _setIsSuperuserUsecase.execute(active);
    if (isClosed) return;
    if (result case Err(:final failure)) {
      emit(state.copyWith(failure: failure));
      return;
    }

    final currentSettings = state.storedSettings;
    if (currentSettings == null) return;
    final resetsNetwork = !active && !currentSettings.environment.isMainnet;
    emit(
      state.copyWith(
        storedSettings: currentSettings.copyWith(
          isSuperuser: active,
          environment: resetsNetwork
              ? Environment.mainnet
              : currentSettings.environment,
          isDevModeEnabled: resetsNetwork
              ? false
              : currentSettings.isDevModeEnabled,
        ),
      ),
    );
  }

  Future<void> changeThemeMode(AppThemeMode themeMode) async {
    final settings = state.storedSettings;
    log.info(
      'Theme mode changed to: ${themeMode.name} + currentThemeMode: ${settings?.themeMode.name}',
    );
    final result = await _setThemeModeUsecase.execute(themeMode);
    if (result case Err(:final failure)) {
      emit(state.copyWith(failure: failure));
      return;
    }

    emit(
      state.copyWith(
        storedSettings: state.storedSettings?.copyWith(themeMode: themeMode),
      ),
    );
  }

  Future<void> toggleDevMode(bool isEnabled) async {
    final settings = state.storedSettings;

    if (state.revokeSpFailed) {
      emit(state.copyWith(revokeSpFailed: false));
    }

    // If disabling dev mode, revoke the SP wallet first
    if (!isEnabled && settings?.isDevModeEnabled == true) {
      // The revoke use case disposes the live session, deletes the wallet, and
      // emits SilentSetupChanged; the WalletBloc observes that and refreshes itself,
      // so settings never drives the wallet for SP.
      if (await _revokeSpWalletUsecase.execute() case Err()) {
        // The SP owner reports the failure; this only records the refused change.
        log.fine('Developer mode unchanged reason=revoke');
        emit(state.copyWith(revokeSpFailed: true));
        return;
      }
    }

    final result = await _setIsDevModeUsecase.execute(isEnabled);
    if (result case Err(:final failure)) {
      emit(state.copyWith(failure: failure));
      // The revoke above may already have dropped the SP wallet, so the setup
      // flag is re-read even though the dev-mode write itself failed.
      await checkSpWalletSetup();
      return;
    }

    final currentSettings = state.storedSettings;
    emit(
      state.copyWith(
        storedSettings: currentSettings?.copyWith(
          isDevModeEnabled: isEnabled,
          environment: isEnabled
              ? currentSettings.environment
              : Environment.mainnet,
        ),
        revokeSpFailed: false,
      ),
    );
    // A revoke (on toggle-off) drops the SP wallet, so re-read the setup flag.
    await checkSpWalletSetup();
  }

  Future<void> setArkExperimental(bool enabled) async {
    final usecase = _setArkExperimentalUsecase;
    if (usecase == null || !_canChangeExperimental) return;
    final result = await usecase.execute(enabled);
    if (isClosed) return;
    if (result case Err(:final failure)) {
      emit(state.copyWith(failure: failure));
    }
  }

  Future<void> setSilentExperimental(bool enabled) async {
    if (!_canChangeExperimental) return;
    final result = await _revokeSpWalletUsecase.setExperimental(enabled);
    if (isClosed) return;
    if (result case Err(:final failure)) {
      emit(state.copyWith(failure: failure));
    }
    // If persisting the flag failed after revocation, Setup still changed.
    if (!enabled) await checkSpWalletSetup();
  }

  bool get _canChangeExperimental =>
      !isClosed && state.isSuperuser == true && state.isDevModeEnabled == true;

  Future<void> setExchangeTestnetBasicAuth({
    String? username,
    String? password,
  }) async {
    final user = _filled(username);
    final pass = _filled(password);
    final result = await _setExchangeTestnetBasicAuthUsecase.execute(
      username: user,
      password: pass,
    );
    if (result case Err(:final failure)) {
      emit(state.copyWith(failure: failure));
      return;
    }

    emit(
      state.copyWith(
        exchangeTestnetBasicAuthUsername: user,
        exchangeTestnetBasicAuthPassword: pass,
      ),
    );
  }

  Future<void> setRegtestBasicAuth({String? username, String? password}) async {
    final user = _filled(username);
    final pass = _filled(password);
    final result = await _setRegtestBasicAuthUsecase.execute(
      username: user,
      password: pass,
    );
    if (result case Err(:final failure)) {
      emit(state.copyWith(failure: failure));
      return;
    }

    emit(
      state.copyWith(
        regtestBasicAuthUsername: user,
        regtestBasicAuthPassword: pass,
      ),
    );
  }

  static String? _filled(String? text) {
    final trimmed = text?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  Future<bool> toggleErrorReporting(bool enabled) async {
    final settings = state.storedSettings;
    log.config(
      'Error reporting toggled: $enabled was ${settings?.isErrorReportingEnabled}',
    );
    final result = await _setErrorReportingUsecase.execute(enabled);
    if (result case Err(:final failure)) {
      emit(state.copyWith(failure: failure));
      return false;
    }

    emit(
      state.copyWith(
        storedSettings: state.storedSettings?.copyWith(
          isErrorReportingEnabled: enabled,
        ),
      ),
    );
    return true;
  }

  Future<bool> toggleScreenCaptureProtection(bool enabled) async {
    if (isClosed || _isTogglingScreenCaptureProtection) return false;
    _isTogglingScreenCaptureProtection = true;
    try {
      final settings = state.storedSettings;
      log.config(
        'Screen capture protection toggled: $enabled was '
        '${settings?.screenCaptureProtectionEnabled}',
      );
      final result = await _setScreenCaptureProtectionUsecase.execute(enabled);
      if (isClosed) return false;
      final storedSettings = state.storedSettings?.copyWith(
        screenCaptureProtectionEnabled: enabled,
      );
      switch (result) {
        case Err(failure: final SettingsScreenCaptureFailure failure):
          // The preference persisted even though the OS did not confirm it.
          emit(
            state.copyWith(storedSettings: storedSettings, failure: failure),
          );
          return false;
        case Err(:final failure):
          emit(state.copyWith(failure: failure));
          return false;
        case Ok():
          emit(state.copyWith(storedSettings: storedSettings));
          return true;
      }
    } finally {
      _isTogglingScreenCaptureProtection = false;
    }
  }

  Future<void> toggleShowPaymentAnimations(bool enabled) async {
    log.config(
      'Payment animations toggled: $enabled was '
      '${state.storedSettings?.showPaymentAnimations}',
    );
    final result = await _setShowPaymentAnimationsUsecase.execute(enabled);
    if (result case Err(:final failure)) {
      emit(state.copyWith(failure: failure));
      return;
    }

    emit(
      state.copyWith(
        storedSettings: state.storedSettings?.copyWith(
          showPaymentAnimations: enabled,
        ),
      ),
    );
  }

  Future<Result<bool, SettingsFailure>> togglePayjoinEnabled(
    PayjoinAction action,
    bool enabled, {
    required Future<bool> Function() requestConsent,
  }) async {
    log.config(
      'Payjoin ${action.name} toggled: $enabled was '
      '${state.isPayjoinEnabled(action)}',
    );
    final result = await _setPayjoinEnabledUsecase.execute(
      action,
      enabled,
      requestConsent: requestConsent,
    );
    return result.fold((updated) {
      final policy = state.payjoinPolicy;
      if (policy != null && policy.allows(action) != updated) {
        emit(
          state.copyWith(
            payjoinPolicy: policy.withAction(action, enabled: updated),
          ),
        );
      }
      return Ok(updated);
    }, (failure) => Err(failure));
  }

  /// Throws [ArgumentError] via the usecase if [amountSat] is out of policy.
  Future<void> setPayjoinMinAmount(int amountSat) async {
    log.config(
      'Payjoin min amount set to: $amountSat was '
      '${state.payjoinMinAmountSat}',
    );
    final result = await _setPayjoinMinAmountUsecase.execute(amountSat);
    if (result case Err(:final failure)) {
      emit(state.copyWith(failure: failure));
      return;
    }

    emit(
      state.copyWith(
        payjoinPolicy: state.payjoinPolicy?.copyWith(
          minimumAmount: Sats.fromInt(amountSat),
        ),
      ),
    );
  }

  /// See [setPayjoinMinAmount]'s doc comment — same bounds-enforcement shape.
  Future<void> setPayjoinExpireAfterSec(int expireAfterSec) async {
    log.config(
      'Payjoin expiry set to: $expireAfterSec was '
      '${state.payjoinExpireAfterSec}',
    );
    final result = await _setPayjoinExpireAfterSecUsecase.execute(
      expireAfterSec,
    );
    if (result case Err(:final failure)) {
      emit(state.copyWith(failure: failure));
      return;
    }

    emit(
      state.copyWith(
        payjoinPolicy: state.payjoinPolicy?.copyWith(
          sessionLifetime: Duration(seconds: expireAfterSec),
        ),
      ),
    );
  }
}

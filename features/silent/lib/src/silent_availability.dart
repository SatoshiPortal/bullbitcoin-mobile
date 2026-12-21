import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'domain/silent_failure.dart';
import 'domain/usecases/revoke_sp_wallet_usecase.dart';

/// Silent owns its global experimental opt-in/opt-out independently of whether
/// a wallet exists.
abstract interface class SilentAvailability implements Listenable {
  bool get showSwitch;
  bool? get enabled;
  bool get busy;
  ValueListenable<bool> get effective;

  static bool visible(NetworkEnv? network, bool superuser, bool experimental) =>
      superuser &&
      experimental &&
      BitcoinNetwork.values.any(
        (bitcoin) =>
            bitcoin.env == network &&
            NetworkCapabilities.supports(
              bitcoin,
              NetworkCapability.silentPayments,
            ),
      );
}

/// Setup-only owner; revocation cannot be bypassed by a settings caller.
final class SilentExperimental extends ChangeNotifier
    implements SilentAvailability {
  static const _key = 'silent.experimental.enabled';
  final SharedPreferencesAsync _flags;
  final RevokeSpWalletUsecase _revoke;
  final ValueNotifier<bool> _effective = ValueNotifier(false);
  StreamSubscription<Object?>? _consent;
  DeveloperEnvironmentPreferences? _developer;
  bool? _enabled;
  bool _revoking = false;
  bool _busy = false;
  bool _closed = false;

  SilentExperimental._(this._flags, this._revoke);

  static Future<SilentExperimental> open(
    Preferences preferences, {
    required RevokeSpWalletUsecase revoke,
    SharedPreferencesAsync? store,
    Future<bool> Function()? hasExistingWallet,
  }) async {
    final value = SilentExperimental._(
      store ?? SharedPreferencesAsync(),
      revoke,
    );
    value._developer = (await preferences.readDeveloperEnvironment()).fold(
      (settings) => settings,
      (_) => null,
    );
    try {
      final stored = await value._flags.getBool(_key);
      value._enabled =
          stored ??
          (hasExistingWallet == null ? false : await hasExistingWallet());
    } on Exception {
      // An unreadable store isn't a missing preference. Fail closed.
    }
    value._publish();
    value._consent = preferences.watchDeveloperEnvironment().listen((result) {
      value._developer = result.fold((settings) => settings, (_) => null);
      value._publish();
    });
    return value;
  }

  @override
  bool get showSwitch {
    final settings = _developer;
    return settings != null &&
        SilentAvailability.visible(
          settings.environment.networkEnv,
          settings.isSuperuser == true,
          settings.isDevModeEnabled == true,
        );
  }

  @override
  bool? get enabled => _enabled;
  @override
  bool get busy => _busy;
  bool get allowsOperations => _enabled == true && !_revoking;
  @override
  ValueListenable<bool> get effective => _effective;

  Future<Result<void, SilentFailure>> setEnabled(bool value) async {
    if (!showSwitch || _busy || _closed) return const Err(SilentSessionBusy());
    if (value == _enabled) return const Ok(null);
    _busy = true;
    _revoking = !value;
    _publish();
    try {
      if (!value) {
        if (await _revoke.execute() case Err(:final failure)) {
          return Err(failure);
        }
      }
      await _flags.setBool(_key, value);
      _enabled = value;
      return const Ok(null);
    } on Exception {
      return const Err(
        SilentUnexpected('Silent feature preference write failed'),
      );
    } finally {
      _busy = false;
      _revoking = false;
      _publish();
    }
  }

  void _publish() {
    if (_closed) return;
    _effective.value = showSwitch && allowsOperations;
    notifyListeners();
  }

  Future<void> close() async {
    _closed = true;
    await _consent?.cancel();
    _effective.dispose();
    dispose();
  }
}

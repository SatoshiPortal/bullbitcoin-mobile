import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'domain/silent_failure.dart';

/// Silent owns its global opt-out independently of whether a wallet exists.
final class SilentAvailability extends ChangeNotifier {
  static const _key = 'silent.experimental.enabled';
  final SharedPreferencesAsync _flags;
  final ValueNotifier<bool> _effective = ValueNotifier(false);
  StreamSubscription<Object?>? _consent;
  DeveloperEnvironmentPreferences? _developer;
  bool? _enabled;
  bool _revoking = false;
  bool _busy = false;
  bool _closed = false;

  SilentAvailability._(this._flags);

  static Future<SilentAvailability> open(Preferences preferences) async {
    final value = SilentAvailability._(SharedPreferencesAsync());
    value._developer = (await preferences.readDeveloperEnvironment()).fold(
      (settings) => settings,
      (_) => null,
    );
    try {
      value._enabled = await value._flags.getBool(_key) ?? true;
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

  bool get showSwitch {
    final settings = _developer;
    return settings != null &&
        visible(
          settings.environment.networkEnv,
          settings.isSuperuser == true,
          settings.isDevModeEnabled == true,
        );
  }

  bool? get enabled => _enabled;
  bool get busy => _busy;
  bool get allowsOperations => _enabled == true && !_revoking;
  ValueListenable<bool> get effective => _effective;

  Future<Result<void, SilentFailure>> setEnabled(
    bool value, {
    required Future<Result<void, SilentFailure>> Function() revoke,
  }) async {
    if (!showSwitch || _busy || _closed) return const Err(SilentSessionBusy());
    if (value == _enabled) return const Ok(null);
    _busy = true;
    _revoking = !value;
    _publish();
    try {
      if (!value) {
        if (await revoke() case Err(:final failure)) return Err(failure);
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

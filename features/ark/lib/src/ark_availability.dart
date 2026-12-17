import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'domain/ark_failure.dart';

/// Global permission to show Ark and start new work. Per-account preferences
/// still apply, and protective background maintenance does not use this gate.
abstract interface class ArkAvailability implements Listenable {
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
            NetworkCapabilities.supports(bitcoin, NetworkCapability.ark),
      );
}

/// Setup-only owner of the persisted opt-out.
final class ArkExperimental extends ChangeNotifier implements ArkAvailability {
  static const _key = 'ark.experimental.enabled';
  final SharedPreferencesAsync _flags;
  final ValueNotifier<bool> _effective = ValueNotifier(false);
  final bool _profileAdmitted;
  StreamSubscription<Object?>? _consent;
  DeveloperEnvironmentPreferences? _developer;
  bool? _enabled;
  bool _busy = false;
  bool _closed = false;

  ArkExperimental._(this._flags, this._profileAdmitted);

  static Future<ArkExperimental> open(
    Preferences preferences, {
    required bool profileAdmitted,
    SharedPreferencesAsync? store,
  }) async {
    final value = ArkExperimental._(
      store ?? SharedPreferencesAsync(),
      profileAdmitted,
    );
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

  @override
  bool get showSwitch {
    final settings = _developer;
    return _profileAdmitted &&
        settings != null &&
        ArkAvailability.visible(
          settings.environment.networkEnv,
          settings.isSuperuser == true,
          settings.isDevModeEnabled == true,
        );
  }

  @override
  bool? get enabled => _enabled;
  @override
  bool get busy => _busy;
  @override
  ValueListenable<bool> get effective => _effective;

  Future<Result<void, ArkFailure>> setEnabled(bool value) async {
    if (!showSwitch || _busy || _closed) {
      return const Err(ArkServiceUnavailableFailure());
    }
    _busy = true;
    _publish();
    try {
      await _flags.setBool(_key, value);
      _enabled = value;
      return const Ok(null);
    } on Exception {
      return const Err(ArkFeatureStorageFailure());
    } finally {
      _busy = false;
      _publish();
    }
  }

  void _publish() {
    if (_closed) return;
    _effective.value = showSwitch && _enabled == true;
    notifyListeners();
  }

  Future<void> close() async {
    _closed = true;
    await _consent?.cancel();
    _effective.dispose();
    dispose();
  }
}

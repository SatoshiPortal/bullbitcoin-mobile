import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'domain/ark_failure.dart';

/// Global permission to show Ark and start new work. Per-account preferences
/// still apply, and protective background maintenance does not use this gate.
final class ArkAvailability extends ChangeNotifier {
  static const _key = 'ark.experimental.enabled';
  final SharedPreferencesAsync _flags;
  final ValueNotifier<bool> _effective = ValueNotifier(false);
  StreamSubscription<Object?>? _consent;
  DeveloperEnvironmentPreferences? _developer;
  bool? _enabled;
  bool _busy = false;
  bool _closed = false;

  ArkAvailability._(this._flags);

  static Future<ArkAvailability> open(Preferences preferences) async {
    final value = ArkAvailability._(SharedPreferencesAsync());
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
      superuser && experimental && network == NetworkEnv.regtest;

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

import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:settings/src/domain/settings_failure.dart';
import 'package:meta/meta.dart';

typedef ApplyScreenCaptureProtection = Future<bool> Function(bool enabled);

class SetScreenCaptureProtectionUsecase {
  final Preferences _preferences;
  final ApplyScreenCaptureProtection _applyScreenCaptureProtection;

  const SetScreenCaptureProtectionUsecase({
    required this._preferences,
    required this._applyScreenCaptureProtection,
  });

  @useResult
  Future<Result<void, SettingsFailure>> execute(bool enabled) async {
    final result = await _preferences.setScreenCaptureProtectionEnabled(
      enabled,
    );
    if (result case Err(:final failure)) {
      return Err(SettingsStorageFailure(failure.logMessage));
    }
    final applied = await _applyScreenCaptureProtection(enabled);
    if (!applied) return const Err(SettingsScreenCaptureFailure());
    return const Ok(null);
  }
}

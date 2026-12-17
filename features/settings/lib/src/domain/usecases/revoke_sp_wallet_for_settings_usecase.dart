import 'package:primitives/primitives.dart';
import 'package:silent/silent.dart';
import 'package:settings/src/domain/settings_failure.dart';

/// Settings feature's own use case wrapping the Silent Payments facade, so the
/// `SettingsCubit` never calls `Silent` directly (AGENTS.md rule #4).
class RevokeSpWalletForSettingsUsecase {
  final Silent _silent;
  final Future<Result<void, SilentFailure>> Function(bool)? _setExperimental;

  RevokeSpWalletForSettingsUsecase({
    required this._silent,
    this._setExperimental,
  });

  Future<Result<void, SettingsFailure>> execute() async =>
      (await _silent.revoke()).mapErr(
        (_) => const SettingsStorageFailure('Silent revoke failed'),
      );

  /// The Silent owner uses the same revoke use case as [execute] before
  /// writing the opt-out. Master-off revokes without changing that preference.
  Future<Result<void, SettingsFailure>> setExperimental(bool enabled) async {
    final set = _setExperimental;
    if (set == null) return const Err(SettingsStorageFailure());
    return (await set(enabled)).mapErr(
      (_) => SettingsStorageFailure(
        'Silent experimental preference change failed',
      ),
    );
  }
}

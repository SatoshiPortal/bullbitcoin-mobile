import 'package:bull_ark/bull_ark.dart' show ArkFailure;
import 'package:primitives/primitives.dart';

import '../settings_failure.dart';

final class SetArkExperimentalUsecase {
  final Future<Result<void, ArkFailure>> Function(bool) _setEnabled;

  const SetArkExperimentalUsecase(this._setEnabled);

  Future<Result<void, SettingsFailure>> execute(bool enabled) async =>
      (await _setEnabled(enabled)).mapErr(
        (_) =>
            SettingsStorageFailure('Ark experimental preference write failed'),
      );
}

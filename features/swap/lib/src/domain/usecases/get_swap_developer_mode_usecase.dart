import 'package:preferences/preferences.dart';

class GetSwapDeveloperModeUsecase {
  final Preferences _preferences;

  const GetSwapDeveloperModeUsecase(this._preferences);

  Future<bool> execute() async => (await _preferences.fetch()).fold(
    (settings) =>
        settings.isSuperuser == true && settings.isDevModeEnabled == true,
    (_) => false,
  );
}

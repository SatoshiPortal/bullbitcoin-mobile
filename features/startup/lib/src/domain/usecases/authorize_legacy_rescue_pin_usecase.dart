import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:startup/src/domain/app_startup_failure.dart';
import 'package:startup/src/domain/legacy_rescue_ports.dart';

/// Compares the historical PIN inside the adapter. The entered value lives
/// only for the duration of the call.
final class AuthorizeLegacyRescuePinUsecase {
  final LegacyRescuePort _port;

  const AuthorizeLegacyRescuePinUsecase(this._port);

  @useResult
  Future<Result<void, LegacyRescueFailure>> execute(String pin) async {
    try {
      return await _port.authorize(pin);
    } on Exception {
      return const Err(LegacyRescuePinUnavailableFailure());
    }
  }
}

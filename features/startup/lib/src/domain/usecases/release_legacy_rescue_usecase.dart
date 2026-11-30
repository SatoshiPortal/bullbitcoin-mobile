import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:startup/src/domain/app_startup_failure.dart';
import 'package:startup/src/domain/legacy_rescue_ports.dart';

/// Revokes the rescue session when the app leaves the foreground or the
/// terminal screen goes away.
final class ReleaseLegacyRescueUsecase {
  final LegacyRescuePort _port;

  const ReleaseLegacyRescueUsecase(this._port);

  @useResult
  Future<Result<void, LegacyRescueFailure>> execute() async {
    try {
      return await _port.revoke();
    } on Exception {
      return const Err(LegacyRescueUnexpectedFailure());
    }
  }
}

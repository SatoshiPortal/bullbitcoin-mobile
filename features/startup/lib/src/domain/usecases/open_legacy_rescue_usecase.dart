import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:startup/src/domain/app_startup_failure.dart';
import 'package:startup/src/domain/legacy_rescue_ports.dart';

/// Opens the terminal rescue over the previous install's storage.
final class OpenLegacyRescueUsecase {
  final LegacyRescuePort _port;

  const OpenLegacyRescueUsecase(this._port);

  @useResult
  Future<Result<LegacyRescueAdmission, LegacyRescueFailure>> execute() async {
    try {
      return await _port.open();
    } on Exception {
      // The port crosses the native boundary; nothing it throws may crash the
      // only screen this cohort can reach.
      return const Err(LegacyRescueUnexpectedFailure());
    }
  }
}

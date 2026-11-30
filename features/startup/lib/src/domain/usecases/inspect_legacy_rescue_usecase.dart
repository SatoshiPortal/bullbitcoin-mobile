import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:startup/src/domain/app_startup_failure.dart';
import 'package:startup/src/domain/legacy_rescue_ports.dart';

/// Classifies the previous install's storage before anything is opened.
final class InspectLegacyRescueUsecase {
  final LegacyRescuePort _port;

  const InspectLegacyRescueUsecase(this._port);

  @useResult
  Future<Result<LegacyRescueAdmission, LegacyRescueFailure>> execute() async {
    try {
      return await _port.inspect();
    } on Exception {
      return const Err(LegacyRescueUnexpectedFailure());
    }
  }
}
